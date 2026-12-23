# Rooms and protocol

The room server in `server/` runs online battles of the auto-battler. It decides everything; clients
send wishes and show results. This page covers all modes. The
[two-player challenge](coop.md) adds its own flow.

The version is `protocol_version` in `data/server_config.json`. A client with another version is
refused with `version_mismatch`.

## Modes and seats

| Mode | Seats (side) |
| --- | --- |
| `1v1` | `s0` (`player`), `s1` (`opponent`) |
| `2v2` | `s0` (`a1`), `s1` (`b1`), `s2` (`a2`), `s3` (`b2`) |
| `coop_pve` | `s0` (`a1`), `s1` (`a2`), against two AI trainers `b1` and `b2` |

`s0` is the host. Guests fill the other seats in order.

`2v2` is switched off by default (`pvp_2v2_enabled`). Creating such a room then returns
`mode_unavailable`, and the client does not offer it.

## Room states

```
waiting_for_guest -> both_joined -> countdown -> playing -> finished
                         |                                     |
                         +-> planning (coop_pve only) <--------+
closed: from any state
```

- The countdown starts when every seat is taken, online and ready.
- Before the battle, a guest who leaves frees the seat, and the same invite works again. When the host
  leaves, the room closes.
- A rematch needs every seat online and its vote.
- Rooms that nobody uses close after a while (`room_idle_timeout`).

### Disconnecting during a battle

The battle pauses for everyone, and the seat has `reconnect_grace` seconds to return. After that its
team loses. Each seat may cause only `max_pauses_per_seat` pauses per battle, so nobody can stall a
match by reconnecting forever. After that the battle continues while the grace period runs.

## HTTP

Bodies are JSON. Requests to create, join, resume or claim include `protocol_version`.

| Request | Purpose |
| --- | --- |
| `POST /api/rooms` | Create a room: `mode`, `difficulty` and `team` |
| `POST /api/rooms/join` | Take a seat: `invite_token`, `team` |
| `POST /api/rooms/resume` | Return to a seat with a `resume_ticket` |
| `GET /api/rooms/<id>` | Room state. Needs the seat's session token as bearer token |
| `POST /api/rooms/<id>/leave` | Leave. Needs the session token |
| `POST /api/coop/result`, `POST /api/coop/ack` | Fetch and confirm a challenge result |
| `POST /api/saves/create`, `read`, `update` | [Cloud backup](progression.md#export-and-cloud-backup) of a save |
| `POST /api/admin/drain` | [Prepare for a restart](server_runbook.md#draining-before-an-update) |
| `GET /healthz` | State of the server |

`team` is a list of three different family ids. It is required in the challenge and optional in 1v1.
Creating or joining returns the seat, a `session_token`, a `resume_ticket` and `ws_url`. The host also
gets `invite_token` and `invite_path`.

Errors have the form `{"error": code, "message": text}`:

| Status | Codes |
| --- | --- |
| 400 | `bad_request`, `version_mismatch`, `mode_unavailable`, `invalid_difficulty`, `invalid_team`, `invalid_save`, `invalid_code` |
| 401 | `unauthorized`, `ticket_invalid` |
| 404 | `not_found`, `room_not_found`, `invite_not_found`, `claim_not_found`, `save_not_found` |
| 405, 409, 410 | `method_not_allowed`; `room_full`, `save_conflict`; `room_closed` with a `reason` |
| 429 | `rate_limited` |
| 503 | `server_full`, `server_draining`, `store_unavailable`, `storage_unavailable` |

## WebSocket

Each message is a JSON object with its type in `t`. A `Vector2` is written as `{"__v2": [x, y]}`
(`scripts/net/serde.gd`). `server/ws_schema.gd` checks the types of all fields.

### From the client

| Message | Fields |
| --- | --- |
| `hello` | `v`, `room_id`, `session_token`, optional `caps`. Must come first |
| `ping` | `ts` |
| `ready` | `seq`, `ready` |
| `play_card` | `seq`, `card_id`, `target` with `unit_id` or `point` |
| `set_team` | `seq`, `team`. Only before a battle; clears the ready mark |
| `rematch`, `leave` | `seq` |
| `set_difficulty`, `select_opponent`, `team_ping`, `support`, `lane` | Challenge only, see [there](coop.md#messages) |

### From the server

| Message | Meaning |
| --- | --- |
| `welcome` | The seat, and `last_seq`, the last intent the server has processed |
| `room` | The whole room state, sent on every change |
| `start` | A battle begins, or continues after a reconnect. Contains `match_seq` and `config_hash` |
| `snapshot` | Battle state as this seat may see it |
| `events` | Battle events since the last message |
| `ack` | Answer to one intent: `seq`, `ok`, `reason` |
| `paused`, `resumed` | A seat lost its connection, or is back |
| `error` | A code, such as `bad_message`, `rate_limited`, `room_not_found` or `room_closed` |
| `pong` | Answer to `ping` |
| `coop_result`, `lane_support`, `lane_mode`, `team_ping` | Challenge only |

`snapshot_hz` sets how often a 1v1 seat gets a snapshot. A seat never receives another player's hand,
private card events or the battle seed.

Close codes: 1000 normal, 1008 rule broken, 1009 message too big, 1011 server problem, 4000 the seat was
opened elsewhere. A client must not reconnect after 4000, or two tabs would keep pushing each other out.

### Intents and acknowledgements

Every intent has a `seq` that only grows. The server answers each one once and remembers recent answers,
so a repeated message is answered again but not executed again.

- `ready`, `rematch` and `leave` are sent again after a timeout.
- `play_card` is not. A late card would act on a situation that has passed. The client drops it instead.
- After a reconnect, the client asks for the answers up to `last_seq` and gives up on later intents.
- A `seq` is never used twice, because the first message might still arrive.

## Credentials

| Secret | Use | Kept by the client in |
| --- | --- | --- |
| Invite token | Join a room. Part of the invite link | The link |
| Session token | Speak for a seat | Session storage of the tab |
| Resume ticket | Return after closing the tab. Works once and is replaced each time | Local storage |
| Claim token | Fetch the result of a challenge | The save |

The server stores hashes, not the secrets, except claim tokens while their room exists. Secrets do not
appear in logs. Apart from the invite link, they never appear in a URL.

A second connection with the same session replaces the first one.

## Adventure connections

An adventure client uses the same WebSocket port, but its first message has the type `prologue`.
From then on `server/prologue_hub.gd` passes its messages to the adventure worker. They follow the
adventure's own format, handled in `adventure/server/rooms/`.
