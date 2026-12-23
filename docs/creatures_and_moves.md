# Creatures and moves

All content is JSON in `data/`. `BattleConfig.load_default` in `scripts/battle/battle_config.gd` merges
it once and shares the result between client, server and tests.

Words used here: a **form** is one creature, such as `ivysaur`. A **family** is an evolution line, named
after a form of it. A family is what a player unlocks and puts in a team. An **evolution route** is a
separate family that shares its early stages with another, such as the different evolutions of Eevee.

## Files

| File | Content |
| --- | --- |
| `data/battle_config.json` | Rules, type chart, statuses, terrains, AI profiles, and a few hand-made creatures and moves |
| `data/roster_001_151.json` | The first 151 forms with their base values |
| `data/roster_expansions.json` | The list of content packs, in loading order |
| `data/johto/`, `data/hoenn/` | Packs with creatures of later generations |
| `data/chapter1/` to `data/chapter5/` | Packs with the original creatures of the story adventure |
| `data/moves_canon.json` | Moves adapted from the original games, and who can learn them |
| `data/curated_moves.json`, `data/curated_loadouts_151.json` | Hand-picked moves of the first 151 forms |
| `data/identity/` | Roles, stances and rules. See [Identities](identities.md) |
| `data/partner_support.json` | What each form does when it enters as a partner |
| `data/ultimate_profiles.json` | The pattern that follows the hit of each signature move |
| `data/attack_patterns.json` | Special shapes of ordinary attacks per form |
| `data/adventure_roster.json`, `data/adventure_moves.json`, `data/adventure_ultimates.json` | The released families, their extra move and their tuning for challenges |
| `data/battle_sprite_silhouettes.json` | Measured sprite sizes, used to draw creatures at matching sizes |

`data/roster_001_100.json` is an older source. Only the move generator and some tests read it.

In file names and code, "adventure" has two meanings. In `data/adventure_*.json` it means the challenge
modes of the auto-battler. The directory `adventure/` is the story adventure, which uses the same
released numbers.

## Merge order

Later layers win, and each layer changes only the fields it contains:

1. `moves_canon.json`
2. the roster and all packs
3. `battle_config.json`
4. identities
5. curated moves and loadouts
6. partner support, signature patterns and attack patterns

A broken or missing optional file does not stop the game. The earlier layer stays in place and
`merge_issues` records the problem. Tests require this list to be empty.

`fingerprint()` returns a hash of the merged result. The server reports it as `config_hash`, so you can
see whether a client and a server were built from the same content.

For the challenge modes, `for_adventure()` then adds the extra move and the tuning of the released
families.

## Content packs

A pack is one JSON file. It may contain:

| Section | Content |
| --- | --- |
| `forms` | Number, id, names, types, family and stage of each form. Numbers and ids are unique across all packs |
| `creatures` | Base values, moves, size and evolution stages of each new family |
| `moves` | New moves |
| `loadouts` | Moves, signature and partner skill of each form, with the source |
| `partner_profiles`, `partner_forms` | Partner support effects and the form that uses each |
| `ultimate_profiles`, `attack_patterns` | As in the files above |
| `evolution_additions`, `evolution_starters`, `evolution_routes` | A later stage, an earlier stage or a new route for an existing family |
| `egg_tiers`, `pve_pools`, `default_unlocks` | Where players meet the family |
| `vfx_profiles` | Effects of the new moves |
| `sources` | Where species data and sprites come from |

`scripts/battle/roster_catalog.gd` reads the packs and rejects duplicates.

## Adding a creature

A contributed creature is a single file, see [Adding a creature](adding_creatures.md). The built-in
families keep their identity and texts in separate files:

1. Write a pack, or extend one, and list it in `data/roster_expansions.json`.
   `data/johto/0152_chikorita.json` is a complete example with three stages.
2. Add `data/identity/<family>.json` and the family's entry in `data/identity/index.json`.
3. Add names and descriptions in English and Chinese to a table in `data/i18n/`.
4. Provide sprites in the PMD SpriteCollab layout in `assets/pokemon/<form>/`: `AnimData.xml`, the
   `*-Anim.png` sheets and `credits.txt`. Only original creatures may be committed. Record them in the
   [asset inventory](../assets/ASSETS.md). Without sprites the game shows a placeholder.
5. To release the family in the challenge modes, add it to `data/adventure_roster.json` and give it an
   extra move in `data/adventure_moves.json`.
6. Write a test like `tests/creatures/test_johto_chikorita.gd`, then run it together with
   `tests/creatures/test_identity_data.gd` and `tests/app/test_i18n_tables.gd`.
7. Compare strength with `tools/balance/round_robin.py`.

The original creatures of the story are generated. `adventure/tools/art_gen/` contains the scripts for
their sprites and for the packs in `data/chapter1/` to `data/chapter5/`. Change the scripts, not the
packs. To make a creature appear in the story, see
[Writing an episode](../adventure/docs/episodes.md) and `adventure/server/world/zones.py`.

## Moves

Each move has a `kind`, such as `melee`, `projectile`, `dash`, `status`, `heal`, `field`, `protect` or
`signature`, and the numbers that kind needs. A form has two regular moves, one signature and one
partner skill. One of the regular moves must deal damage.

`data/moves_canon.json` is written by `tools/moves/build_moves.py`. Edit `spec_moves.py` or
`spec_families.py` in `tools/moves/` and run the generator again. [Its notes](../tools/moves/README.md)
give the commands.

### Where the canon moves come from

Learnsets, names and base numbers come from [PokéAPI](https://pokeapi.co/). Each form uses the
Scarlet and Violet learnset. Forms missing there use the latest main game that contains them, which is
Brilliant Diamond and Shining Pearl for this set. A form never gets a move that neither it nor an
earlier stage can learn, and a test checks this. The summaries are our own words.

### How turn-based numbers became real-time ones

The original numbers are a starting point, not a promise. The `notes` of each move say what was changed.

- Power is scaled down and compressed, separately for melee, projectile and signature moves.
- Moves with few uses in the original games get longer cooldowns.
- Priority shortens the windup.
- Low accuracy becomes spread for projectiles and a longer windup for other moves.
- An added effect with a chance of at least 30 % always happens but is short. Rarer ones are left out.
- Control is short, because losing control for seconds feels worse in real time.
- Healing is much smaller per use, because it can be used again and again.
- Rain and similar weather became terrain.
- Recoil, charging turns and money or berry effects are not implemented.

Later tuning may differ from these rules. The numbers in the data files are what counts.
