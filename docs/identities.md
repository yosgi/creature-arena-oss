# Identities

An identity makes an evolution line play differently from others with similar stats. It combines a
**role**, a **stance** and a few **rules**. The engine is `scripts/battle/identity_rules.gd`; the
content is one file per line in `data/identity/`.

## Roles and stances

A role belongs to the whole evolution line. Its AI looks for these situations:

| Role | Behaviour |
| --- | --- |
| `attacker` | Keeps its range, looks for a free line of fire, steps back when crowded |
| `speedster` | Circles outside the danger zone, dives in after a key enemy move, leaves again |
| `all_rounder` | Keeps trading blows or retreats, depending on HP and cooldowns |
| `defender` | Stands between a threat and an ally. Alone, it advances and holds its ground |
| `supporter` | Stays behind an ally to heal and strengthen. Alone, it keeps its distance and heals itself |

A stance belongs to one form, so evolution can change how a creature moves. `data/identity/roles.json`
defines the parameters of roles and stances. The AI merges role, then stance, then the form's own
`ai_profile`; later values win.

Role choices follow Pokémon UNITE where that game has the species. `role_source` records this as
`unite`, `unite_extended` (a related form) or `project` (our own choice), with a link in `source_url`.

## The file of a line

`data/identity/index.json` lists all lines in order. Each `data/identity/<family>.json` contains:

| Field | Meaning |
| --- | --- |
| `family_id`, `role`, `batch` | The line, its role, and a content group used by some tests and text tables |
| `forms.<form>` | `stage`, `stance`, `identity_key` and optional overrides, below |
| `identities.<key>` | `counters` and `rules` |
| `vfx_profiles`, `sfx_sounds` | Effects and sounds used only by this line |

A form may override `preferred_range`, `action_interval_multiplier`, `move_speed_multiplier`,
`stat_mult`, `ai_profile`, `moves`, `signature` and `partner_skill`. It changes only what it names.
`move_tuning` adjusts numbers of a move for this form. That creates a separate move with the id
`<move>@<form>`, so other creatures keep the original. Write the reason for a change in `notes`.

`audit` says what was checked. Set `phone_verified` only after someone has played the form on a phone.

## Rules

A rule waits for a trigger, checks conditions and runs effects:

```json
{"id": "static_release",
 "trigger": {"on": "hit", "moves": "basic", "require": {"counter": {"id": "static", "min": 3}}},
 "icd": 2.5, "icd_scope": "target",
 "effects": [
   {"do": "counter_consume", "id": "static", "n": 3},
   {"do": "apply_status", "status": "paralysis", "duration": 1.5, "to": "target"}]}
```

| Part | Values |
| --- | --- |
| `trigger.on` | `hit`, `cast`, `damaged`, `dash_end`, `status_applied`, `ally_low`, `periodic`, `moved`, `enter`, `evolve`, `kill`, `signature_hit`, `enemy_windup` |
| `trigger.moves` | `basic`, `signature`, `partner`, `any`, or move ids |
| `trigger.require` | Conditions on HP, distance, statuses, counters, move type, allies or stance. `REQUIRE_KEYS` in the engine lists them |
| `effects[].do` | `bonus_damage`, `chain`, `apply_status`, `knockback`, `self_dash`, `blink`, `zone`, `shield`, `heal`, `counter_add`, `counter_set`, `counter_consume`, `buff`, `cooldown`, `temp_stance`, `redirect`, `reflect`, `grab` |
| `icd`, `icd_scope` | Internal cooldown in seconds, and whether it counts per target |
| `decision`, `vfx`, `sfx` | Names for the log, the effect and the sound |

Good examples are `data/identity/pikachu.json` and `data/identity/squirtle.json`.

## What rules may not do

These limits keep fights fair and battles reproducible. The engine enforces them.

- Rules use only the simulation's random numbers and its step time.
- A rule cannot trigger another rule. Loops are therefore impossible.
- `hit`, `damaged` and `status_applied` rules have a minimum cooldown, so fast attackers do not gain
  more than slow ones without limit.
- Rule damage goes through the normal damage formula, but it does not charge the signature.
- Healing, shields and redirected damage from a partner are scaled down and capped.
- Rules cannot change the terrain or block movement.
- Every strength has an upper bound in `limits` of `data/identity/roles.json`.

## Adding or changing an identity

1. Edit the line's file. A new line also needs an entry in `index.json`.
2. Add the texts in both languages. See [Localization and audio](localization_and_audio.md).
3. Run `tests/creatures/test_identity_data.gd`. It checks ids, limits, roles and that each line has a
   rule no other line has.
4. Add a test with a scripted situation that shows the main rule firing, and a situation in which an
   opponent avoids it. `tests/creatures/test_identity_a_ref.gd` is a model.

`python3 tools/identity_audit.py` writes an overview of all lines to `build/identity_audit.md` (in Chinese).
