# Two-player challenge

Two players each fight an AI trainer at the same time. The mode is called `coop_pve` in the code. Its
rules are in `server/coop_match.gd` and `server/coop_lanes.gd`; [Rooms and
protocol](rooms_and_protocol.md) covers everything shared with other modes.

## Flow

1. **Planning.** Once both players are in, the server draws two trainers and shows their teams. Both
   players may change their team. The battle starts when both are ready or when the time is up. The time
   stops while someone is offline. Changing the difficulty draws new opponents.
2. **First round.** `s0` fights `b1`, `s1` fights `b2`, in two separate 1v1 battles.
3. **Result.** Two wins win the challenge and two losses lose it. After one win and one loss there is a
   decider.
4. **Decider.** The winner of the first round fights the other AI trainer with a fresh team. The other
   player supports. This battle decides for both.
5. **Next.** The host continues with the next opponent, and the room returns to planning.

Two parallel duels replaced a shared arena with four fighters because the picture was too crowded on a
phone and a stronger player decided everything.

A player who leaves or stays away too long loses only the own battle. The other one goes on.

### Support in the decider

The supporting player has own pokeballs and two actions (`scripts/battle/decider_support.gd`):

- a shield for the fighting creature,
- one of the own creatures as a partner for a few seconds.

Costs and strengths are those of the normal cards. These guests cannot become the active unit and do not
count for victory. Support takes effect a moment after it was sent, so that server and client can apply
it in the same step.

## Local lanes

A duel against an AI needs no second human, so the player's own device can run it. This removes the
delay on each card and the cost of reading many snapshots, which made phones stutter.

1. The server puts the seed and the setup of the duel into `start.lane`. Client and server build the
   same battle with `scripts/battle/coop_lane.gd`.
2. The client plays at once. It sends each card with the step (`tick`) at which it was played, and
   regularly its progress with a hash of the battle state.
3. The server repeats the same inputs at the same steps and compares hashes. Its own result counts.

When something does not fit, the server takes the duel back and sends snapshots as in other modes. The
player keeps playing. `lane_mode` names the reason:

| Reason | Cause |
| --- | --- |
| `desync`, `desync_end` | Different state, or only one side saw the end |
| `rejected_input`, `late_input`, `bad_input` | A card that the server cannot repeat |
| `lag` | The client is too far behind, for example in the background |
| `reconnect` | The local state is lost |
| `declined` | The client refuses, for example because its data differ |

Accepted risks:

- The client knows the seed and could try out moves before playing them. It still cannot fake a result.
  Only challenge rewards are affected, and those are settled on the player's device anyway. Battles
  between players never send the seed.
- Devices may round some floating-point results differently. The duel then falls back to snapshots. The
  log event `coop_lane_fallback` shows how often that happens.

`tests/battle/test_coop_local_lanes.gd` proves that both ways of building the duel stay equal step by
step.

## Rewards

Each player gets a claim token when a battle starts and must store it then. When the challenge ends,
the server saves one result per seat and sends `coop_result`.

- `rewardable` is true if the team won and this seat was online at the end.
- A client that missed the message asks `POST /api/coop/result` with its token, also after a server
  restart. Results are kept for `coop_result_ttl` seconds.
- After saving the reward, the client confirms with `POST /api/coop/ack`. Both sides may repeat a step.
  The battle id makes sure that a reward counts once.
- A 404 can mean that the battle still runs. Do not throw the token away at the first one.

## Messages

| Message | Direction | Content |
| --- | --- | --- |
| `set_difficulty` | From the host | `easy`, `normal` or `hard` |
| `select_opponent` | From the host | `template_id` of one of `next_opponents`; also counts as a vote to continue |
| `team_ping` | Both | `focus` or `shield`, a hint to the teammate |
| `support` | From the supporter | `kind`: `shield` or `partner`, with `unit_id` |
| `lane` | From the client | `match_seq`, `tick`, optional `hash_tick` and `hash`, `over`, `decline`. No `seq` and no answer |
| `lane_support` | To the fighter | Support to apply at `tick` |
| `lane_mode` | To the client | The server has taken the duel back |
| `coop_result` | To the client | The result and the claim token |

A client that supports local lanes sends `coop_local_v1` in `hello.caps`. In a local duel, `play_card`
also needs `tick` and `match_seq`. The first round and the decider have different `match_seq` values.

`start` adds `battle_id`, `coop_round`, `spectating`, `encounter`, `intro_left` for the opening scene, and
`claim_token`. The room state adds `planning_left`, `coop_round`, `coop_outcomes`, `coop_survivor` and
`next_opponents`.

If no valid opponent can be drawn, the room does not start and both players get
`encounter_unavailable`. An empty team would otherwise lose at once.
