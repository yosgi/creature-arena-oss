# Adding a creature

<!-- not in the repository: data/community/*.json -->

A creature is one JSON file in `data/community/`. It holds the numbers, the moves, the battle
identity and the texts in English and Chinese. No game code changes.

You need Python to check the file, and [Godot](../README.md#play) to play with the creature.

## Steps

1. Copy [the example](examples/community/mossling.json) to `data/community/<your_creature>.json` and
   replace `mossling` everywhere with the id of your creature: lower-case letters, digits and `_`.
   Change its number `dex` too: 9601 belongs to the example. The check in step 3 names a free one.
2. Add the file at the end of `packs` in `data/roster_expansions.json`:

   ```json
   "res://data/community/<your_creature>.json"
   ```

3. Check it. The tool says in plain words what is missing or misspelled:

   ```sh
   python3 tools/check_creatures.py
   ```

4. Import and play. Until you have pictures, the creature is a coloured shape.

   ```sh
   godot --headless --path . --import
   godot --path .
   ```

5. Run `tools/ci/run_tests.sh nonserver` and open a pull request.

## What is in the file

| Section | Content |
| --- | --- |
| `content_version` | Any text that is new, for example date and name. |
| `sources` | Who invented the creature and who drew it, with licence. Required. |
| `forms` | One entry per evolution stage: id, names, type, stage. Original creatures set `"original": true` and use a free number above 9000; the check tells you the next one. |
| `creatures` | The numbers of the first stage, and `evolution.stages` with multipliers for the later ones. |
| `loadouts` | For each form: two ordinary moves, the signature move and the partner skill. |
| `moves` | Your own moves. You can also use any move of the game itself in `loadouts`, but not one from another community pack. |
| `ultimate_profiles` | How the signature move plays, for example `orbit`, `storm`, `quake` or `healing`. |
| `partner_forms` | What the creature does when it helps from the bench: a profile of `data/partner_support.json`. |
| `identity` | Its role in a team and its stance, which steers how the AI moves it. |
| `text` | Names and descriptions in `en` and `zh_CN`. |
| `egg_tiers`, `pve_pools` | How rare it is in eggs, and against which opponents it appears. |

`default_unlocks` stays empty: new creatures hatch from eggs.

The numbers `max_hp`, `attack`, `defense` and `speed` belong to the first stage. Take a creature of
the same role as a guide, for example from `data/johto/`. Reviewers look at balance, so a first
guess is fine.

## Moves

`kind` decides what a move does. These are common:

| `kind` | Effect | Also needs |
| --- | --- | --- |
| `projectile` | One shot in a straight line | `projectile_speed` |
| `volley` | Several shots in a fan | `projectile_speed`, `count`, `spread_deg` |
| `melee` | A hit at close range | |
| `dash` | A charge into the opponent | `dash_speed`, `dash_distance` |
| `heal` | Restores health | `heal_pct`, `status_target` |
| `status` | Gives or inflicts a state for some time | `status`, `duration`, `status_target` |
| `signature` | The big move | an entry in `ultimate_profiles` |

Every move has `power`, `range` and two times in seconds: `windup` before it lands, and `cooldown`
until it can be used again. Distances are in arena units; the arena is 480 wide and 576 high.

`vfx_profile` and `sfx` pick the look and the sound. Reuse those of a move that looks similar. Your
own effect goes into a section `vfx_profiles`, in the same format as in `data/vfx_profiles.json`.

Something no `kind` can do needs code in `scripts/battle/`. Open an idea first, so that we can find
the smallest way to do it.

## Pictures

You can open a pull request without pictures and ask for an artist. They must be there before the
creature is merged: without them one test, `test_progress_ui`, fails.

Pictures go to `assets/pokemon/<form id>/`:

- `Walk-Anim.png`, `Idle-Anim.png`, `Attack-Anim.png`, `Pain-Anim.png` and `HitGround-Anim.png`.
  Each has one row per direction, eight rows, and one column per frame, with a transparent
  background.
- `AnimData.xml` with the frame size and the duration of every frame.
- `credits.txt` with the artist and the licence.

`assets/pokemon/labmouse/` is a complete original example. The scripts in
`adventure/tools/art_gen/` can draw simple creatures from code.

Draw it yourself. Sprites from games, traced ones and edited ones cannot be accepted.

## Where players meet it

A listed pack is in the battle core, the egg pools and the collection. Two places need one more step,
and a maintainer helps with it: say in the pull request what you have in mind.

- **Challenge modes** use the families of `data/adventure_roster.json`, with one extra move each in
  `data/adventure_moves.json`.
- **The story.** An [episode](../adventure/docs/episodes.md) or a zone has to use the creature.
