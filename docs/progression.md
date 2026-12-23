# Progression

This page covers the auto-battler. Growth in the story adventure is separate; its numbers are in
`adventure/data/progression.json` and its rules in `adventure/server/creatures/growth.py`.

## Solo challenges

A player picks a difficulty and fights a random trainer. `data/pve_encounters.json` holds the trainers
(`templates`) and the odds for their teams, terrain, AI profile and stat bonus (`procedural`).
`scripts/progress/pve_rules.gd` draws an opponent from a seed. The two-player challenge uses the same
rules and data.

A challenge is a **run**:

1. `begin_pve` draws the opponent and writes the run to the save before the battle starts.
2. `bind_battle` ties the run to the running simulation.
3. `settle_pve` reads the result from that simulation, not from the interface, and gives the reward once.

Reloading the page continues the same run with the same opponent. A bad draw therefore cannot be
rerolled by reloading.

Bonuses for hard opponents are small stat multipliers instead of higher starting stages. A higher
stage changes the outcome far more than any other setting.

## Eggs

Each finished solo challenge gives one mark, also after a loss, and each won two-player challenge gives
one. The third mark turns into an egg. The better
the results behind the marks, the better the odds: a win scores by difficulty, a loss scores 0
(`quality_weights` in `data/egg_pools.json`).

- An egg contains a released family that the player does not own yet. Several unhatched eggs never
  hold the same family.
- After a number of eggs without a rare one, the next is rare (`rare_pity`).
- When a tier has nothing new, the draw moves to another tier. When a player owns everything, the egg
  is a commemorative one.
- The draw depends only on the player's id and the number of eggs so far, so repeating a save cannot
  change it.
- Eggs hatch as soon as the player opens them. `hatch_sec` and the incubator fields are left from
  an earlier timer; old saves still contain them.

`scripts/progress/egg_rules.gd` documents the rules in detail.

## The save

`scripts/progress/save_document.gd` lists every field, validates saves and upgrades old versions.
`save_store.gd` in the same directory reads and writes them. The save lives in the browser's local
storage, or in `user://progress` on desktop.

Writing is careful because players lose months of progress otherwise:

- A change is made on a copy, written, read back and compared, and then written to a backup. Rewards
  appear on screen only after that.
- A damaged save is replaced by the backup. If both are damaged, the originals are kept aside.
- A save from a newer version is opened read-only.
- Only one browser tab may write. It holds a Web Lock, or a lease where the browser has no Web Locks.
  Other tabs show the progress read-only.
- Every reward has a source id, so settling it twice has no effect.

Times are stored in UTC. The clock never runs backwards for the save, even if someone changes the
device time.

Progress is stored on the player's device and can be edited there. Do not treat it as proof of
anything.

### Export and cloud backup

Players can copy their save as text and load it elsewhere. Loading replaces the current save after a
second confirmation.

The room server can also keep a backup (`server/cloud_saves.gd`). The player receives a recovery code
and needs nothing else, so whoever has the code can read and replace the backup. The server stores only a hash of the code.
It never overwrites a newer backup: an update names the version it is based on, and a mismatch returns
`save_conflict`.
