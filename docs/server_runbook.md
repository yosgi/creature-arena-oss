# Server operation

The room server is a headless Godot process. It serves the room API, the WebSocket and, if you like, the
web client. It also starts the adventure worker when someone connects to the story.

## Starting

```sh
godot --headless --path . --import      # once after checkout
godot --headless --path . -s res://server/server_main.gd -- \
  --http-port=8080 --ws-port=8081 --web-root=build/web
```

- Without a web client in `--web-root` the API still works, and `/` shows a short notice.
- Without valid data in `data/pve_encounters.json` only the two-player challenge is disabled. The log
  says `coop_pve_unavailable`.
- `python3` must be in the path for the story adventure.
- Stop the process with Ctrl+C. Rooms exist only in memory, so running battles are lost.

`GET /healthz` returns `ok`, `rooms`, `active_matches`, `draining` and `config_hash`. Compare
`config_hash` with the client's build after an update. A difference means that their game data do not
match.

## Configuration

`data/server_config.json` holds all settings with their defaults. Any of them can be set on the command
line, with dashes instead of underscores: `--reconnect-grace=20`. An unknown option or a bad number stops
the start with exit code 2.

Two more options exist only on the command line: `--config=<path>` for another file, and
`--bind=<address>`. The default address is `*`, which means all interfaces.

| Settings | Purpose |
| --- | --- |
| `public_ws_url` | The WebSocket address given to clients. Set it when a proxy is in front. Otherwise it is built from the request |
| `max_rooms`, `room_weight_2v2` | Capacity. A challenge or 2v2 room counts as several 1v1 rooms |
| `max_rooms_per_ip_per_minute`, `max_live_rooms_per_ip`, `max_messages_per_second` | Limits per client |
| `max_ws_connections`, `max_pending_ws`, `max_ws_per_ip`, `ws_*` | Limits and timeouts of connections |
| `trusted_client_ip_header`, `trusted_proxies` | Where the client address comes from, see below |
| `room_idle_timeout`, `seat_connect_timeout`, `reconnect_grace`, `max_pauses_per_seat` | How long rooms and seats wait |
| `resume_ticket_ttl` | How long a closed tab can return |
| `coop_results_path`, `coop_result_ttl`, `coop_result_max_records` | Storage of challenge results |
| `pvp_2v2_enabled` | Allows 2v2 rooms |
| `drain_*`, `deploy_signers_path`, `ssh_keygen_path` | Draining |

`server/server_config.gd` describes the options. Test the load on your own machine before raising
`max_rooms`. One process uses one CPU core.

## Files to keep

<!-- not in the repository: coop_results.json, cloud_saves/, prologue/ -->

The server writes to Godot's user directory, on Linux
`~/.local/share/godot/app_userdata/Creature Arena/`:

| Path | Content |
| --- | --- |
| `coop_results.json` | Challenge results that players have not claimed yet. Tokens are stored as hashes |
| `cloud_saves/` | Cloud backups of saves. File names are hashes of the recovery codes |
| `prologue/` | Saves and logs of adventure rooms |

Back them up while the server is stopped. Only one server may use a directory. A damaged result file is
renamed and a new one is started.

## Behind a proxy

The server speaks plain HTTP and WebSocket. Let a reverse proxy handle TLS, and bind the server to the
local interface:

```sh
godot --headless --path /srv/creature-arena -s res://server/server_main.gd -- \
  --bind=127.0.0.1 --web-root=/srv/creature-arena/build/web \
  --public-ws-url=wss://game.example.com/ws
```

Caddy:

```
game.example.com {
	encode zstd gzip
	handle /ws* {
		reverse_proxy 127.0.0.1:8081
	}
	handle {
		reverse_proxy 127.0.0.1:8080
	}
}
```

nginx:

```nginx
location /ws {
    proxy_pass http://127.0.0.1:8081;
    proxy_http_version 1.1;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection "upgrade";
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_read_timeout 120s;
}
location / {
    proxy_pass http://127.0.0.1:8080;
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    client_max_body_size 2m;
}
```

**Client addresses.** Limits per client need the real address. The server believes forwarded headers only
from a proxy on the same machine or one listed in `trusted_proxies`. It uses the header named in
`trusted_client_ip_header`, then the last entry of `X-Forwarded-For`, then `X-Real-IP`.

Behind Cloudflare, set `--trusted-client-ip-header=CF-Connecting-IP`, and let only Cloudflare reach your
proxy. Anyone who can bypass it could otherwise invent an address.

The log event `ws_no_client_ip_header` means that the proxy does not pass the address on.

**Adventure rooms** have fixed limits in `adventure/server/rooms/room.py`: 100 rooms at once. One address
holds at most 5, opens 12 per minute and creates 100 per day. An IPv6 /64 network counts as one address, and
its /48 network has limits of its own (20, 40 and 400). At a limit, the room that has been empty longest makes
space, but not within a minute after its players left. A room nobody is in leaves memory after 10 minutes
before the departure and after 15 minutes later on; the adventure is saved and continues from disk. If the
proxy does not pass the address on, the limits per address are off, so check for the event above.

After an error in the game a room goes back to before it and goes on (`adventure/server/rooms/rewind.py`). The
log has the full stack once a minute: `Action of seat N failed` or `Room tick failed`. Only
`Room tick failed, closing the room` means that players lost their connection.
`Rooms went back after an error: N actions, M steps in the last minute` counts all of them, so an error that
players hardly notice still shows.

`adventure/server/server.py`, the local server, listens only on this computer. If you put a proxy in front of
it, the proxy must set or remove `CF-Connecting-IP` itself, because the server believes it.

**Proxy logs.** Invite links contain a secret. Turn off or shorten access logs for `/join/`, and do not log
request bodies of `/api/`.

## Draining before an update

A restart ends all battles. Draining lets them finish first: new rooms are refused, rooms before a battle
close, and running battles continue. Players who come back see that the server is being updated.

Rooms are not saved to disk. Restoring a running battle in a new version would need both versions to
behave the same.

`tools/ci/drain_server.sh` drains and waits until no battle is active. `drain_server.sh undrain` opens the
server again. If the script is interrupted, the server opens by itself after `drain_max_seconds`.

Requests are signed with an SSH key, so the server needs no shared secret:

1. Create an Ed25519 key for your deployment: `ssh-keygen -t ed25519 -f drain_key`.
2. Put the public key on the server, in the file named by `deploy_signers_path`. Git ignores the default
   file. Its format is one line:

   ```text
   creature-arena-ci namespaces="creature-arena-drain" ssh-ed25519 <public key> creature-arena-ci
   ```

3. Give the private key to the script in `DRAIN_SSH_KEY`, and the server's address in `DRAIN_BASE_URL`.
   The script's first lines list the other variables.

Both machines need `ssh-keygen` from OpenSSH 8.2 or later. Without the signers file, every request is
refused with 401. The log gives the reason in `admin_drain_rejected`.

## Logs

The server prints one JSON object per line with `ts` (UTC), `level`, `event` and details. Secrets are
never logged; `server/server_log.gd` removes them as a second safeguard.

| Event | Action |
| --- | --- |
| `coop_results_save_failed` | Results are only in memory. Check disk space and permissions |
| `coop_results_corrupt` | The result file was unreadable. The old file is kept |
| `coop_pve_unavailable`, `encounter_unavailable` | The challenge data are broken |
| `coop_lane_fallback` | Normal now and then. Many `desync` entries mean that clients and server compute differently |
| `rate_limited`, `log_suppressed` | Many requests from one client |
| `ws_no_client_ip_header` | Fix the proxy configuration |

## Limits

- There is one process and no shared state. Several servers would need every request of a room to reach
  the same one.
- A phone in the background stops sending. The server treats it as disconnected after `ws_idle_timeout`.
  The same happens to a hidden tab when you test with two tabs.
- The HTTP server handles one request per connection. It has no compression or partial downloads; the
  proxy can add compression.
- A network that floods the server from many addresses must be stopped at the proxy.

## Publishing the web client

`tools/cloudflare/build.sh` exports the client and packs it as static files for Cloudflare Pages, whose
file size limit makes it necessary to split large files. Set `api_base_url` in `data/client_config.json`
to your room server first. `adventure/server/package_web.py` adds the adventure under `/prologue/` and
takes the WebSocket address from `PROLOGUE_WS_URL`.
