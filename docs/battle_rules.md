# Battle rules

Creatures move, attack and dodge on their own. A player steers the battle with a few cards. All
numbers are in `data/battle_config.json`; section names below refer to that file.

## Sides, teams and modes

A **side** is one trainer's seat. It has a roster, one active unit, pokeballs and a hand. A **team**
is `A` or `B`.

| Mode | Sides |
| --- | --- |
| `1v1` | `player` against `opponent` |
| `2v2` | `a1`, `a2` against `b1`, `b2` |
| `2v1` | `a1`, `a2` against `b1`. The adventure uses it for a shared fight against one strong opponent |

Teammates cannot hurt each other. A side without living units is out while its teammate fights on.

## Cards

Every side holds the same standing cards for the whole battle. Playing one does not remove it.

| Card | Effect |
| --- | --- |
| Swap | Sends in a benched unit. HP, stage and signature charge are kept; shield and most statuses are not |
| Shield | Reduces damage to the active unit for a short time |
| Partner | Calls a benched unit to fight beside the active one for a few seconds. It gives its form's support effect on entry, may use one partner skill, and then rests. A team has at most one partner on the field |
| Evolve | Moves the active unit to its next stage at once |
| Signature | The unit's ultimate, aimed at a point. Only a unit in its final stage has this card |

Cards other than the signature cost pokeballs (`cards.<kind>.cost`). Pokeballs come back over time,
faster while a side takes damage, and from supply barrels (`resources.pokeballs`).

Some code and snapshot fields still speak of drawing cards (`draw_progress`, weights). The current
rules do not draw cards, and `draw_progress` stays 0.

**Evolution** recomputes the stats and keeps the HP already lost, so the unit gains the extra maximum
HP. It can be locked by level in the adventure.

**Signature.** The active unit charges its signature while it is on the field, also before its final
stage. Once the card is ready, the player has a short window to aim it (`manual_priority_window`).
After that the unit fires it by itself when it finds a good target. Every signature marks its area
before it hits. It is cancelled when the unit faints or leaves the field. Sleep and stun do not stop it.

A rejected card returns a reason: `battle_over`, `card_not_in_hand`, `unknown_card`,
`owner_not_active`, `swap_in_progress`, `no_bench`, `swap_cooldown`, `partner_active`,
`partner_cooldown`, `max_stage`, `level_locked`, `unit_busy`, `signature_cooldown`,
`insufficient_pokeballs` or `invalid_target`.

**Barrels** land in the middle of the arena after a warning. The side with the last hit gains pokeball
progress (`barrels`). Barrels do not block movement.

## Damage

`damage_rules.gd` computes a hit as

> power × attack / defense × type × terrain × shield × damage taken × partner × variance × critical

rounded, and at least `damage.min`. Ordinary damaging moves of a unit get the extra factor
`combat.basic_attack_damage_mult`.

- **One attack, one defense.** The original split into physical and special is kept only as
  information.
- **Types.** `type_chart` holds the original chart. The factors of both defending types are
  multiplied, then softened: bonuses shrink by `damage.type_advantage_scale`, resistances by
  `damage.type_resistance_scale`, and nothing falls below `damage.type_min_multiplier`. There is no
  complete immunity. Fights last longer than one hit, and an unlucky matchup should stay playable.
- **Terrain** changes moves of certain types, but only when the attacker has the type of the move.
- **No hidden accuracy roll.** A move with low accuracy in the original games spreads wider or has a
  longer windup here. What a player sees coming is what can hit.
- **Critical hits** use stages (`combat.crit`).

The variance is rolled before the critical hit. Keep that order, because changing it changes every
seeded battle.

## Statuses and control

`statuses` defines every status: stat multipliers or stages, damage or healing over time, control,
protection and immunities. `status_effects.gd` documents the fields. Stat stages stop at
`combat.stat_stage_max`.

Paralysis, sleep, stun and similar statuses are **control**. Only one is active at a time, its length is
capped, and an immunity window follows. Without that window a team could keep an opponent helpless.

## Terrain and fields

`terrains` lists the arena-wide terrains. A new terrain replaces the old one and ends after its
duration. Local fields that moves leave on the ground are separate; see `move_fields.gd`.

## End of a battle

A team loses when all its units have fainted. When both fall in the same step, it is a draw. At
`sim.match_time_limit` the team with the higher sum of remaining HP fractions wins.

The adventure adds special battles: gym arenas (`gym_rules.gd`) and a fight that ends when help
arrives (`story_stand.gd`). Only its referee turns them on.

## The two AIs

- `unit_ai.gd` controls every unit on the field, also those of human players. Modules next to it handle
  targeting, steering, dodging and answers to enemy moves. `role_tactics.gd` adds the behaviour of each
  [role](identities.md).
- `tactics_ai.gd` plays the cards of an AI trainer. It uses the same calls as a player and has no
  hidden information. `tactics_profiles` changes its priorities and thresholds.

## Using the battle core

Create `BattleSim` with a configuration, a seed, seeds per side and a match description:

```gdscript
var sim := BattleSim.new(config, seed, {}, {"mode": "1v1", "seats": [
	{"side": "player", "roster": ["pikachu", "geodude", "abra"]},
	{"side": "opponent", "roster": ["squirtle", "ponyta", "oddish"]},
]})
```

A seat may also set `start_stage`, `stat_mult` and `guests`. Invalid input never fails a battle: it is
replaced by a default and noted in `sim.match_issues`.

| Call | Purpose |
| --- | --- |
| `advance(delta)`, `step()` | Run time or exactly one step |
| `drain_events()` | Take the events since the last call |
| `can_play_card`, `play_card`, `card_targets`, `get_hand`, `get_side_state` | Cards of one side |
| `set_tactics(side, enabled, profile)` | Let the tactics AI play a side |
| `snapshot(viewer_side)`, `load_snapshot(data)` | Public state for one viewer, and a mirror of it |
| `state_hash()` | Compare two simulations of the same battle |

A snapshot contains only the viewer's own hand. Seeds never appear in snapshots or events, so a client
cannot predict rolls. The seed of a battle is hashed together with a label for each purpose, which
keeps the streams independent.

Rules that keep battles reproducible:

- Take random numbers only from the simulation's own generators.
- Measure time in steps, never with the system clock.
- Keep the order of random calls, events and iteration when you refactor.
- Snapshots are a network format. Keep their keys and types.
