# Sound sources: effects

Where each sound effect comes from. Other lists: [identity sounds](identity/SOURCES.md),
[move sounds](moves/README.md), [music](music/SOURCES.md). `data/sfx_config.json` decides when a sound
plays.

## Credit required

The sounds by **leohpaz** are licensed [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The game
credits them under Settings, Credits (`settings.credits` in `data/i18n/app.json`). When you replace or
remove one of these files, update that text.

## Sources

| Name below | Author and page | Licence |
| --- | --- | --- |
| Interface Sounds 1.0 | [Kenney](https://kenney.nl/assets/interface-sounds) | CC0 1.0 |
| Impact Sounds 1.0 | [Kenney](https://kenney.nl/assets/impact-sounds) | CC0 1.0 |
| RPG Audio | [Kenney](https://kenney.nl/assets/rpg-audio) | CC0 1.0 |
| Basic Spell Impacts | [lentikula](https://lentikula.itch.io/freecc0-basic-spell-impacts-sfx) | CC0 |
| 512 Sound Effects (8-bit style) | [Juhani Junkala](https://opengameart.org/content/512-sound-effects-8-bit-style) | CC0, stated in the pack's `INFO.txt` |
| 8 magic attacks | [leohpaz](https://opengameart.org/content/8-magic-attacks) | **CC BY 4.0** |
| 8 heals and buffs | [leohpaz](https://opengameart.org/content/8-heals-and-buffs-sfx) | **CC BY 4.0** |

The three Kenney packs are kept in `asset_library/packs/`. The other packs are not in the repository.

## Project sounds

All files in `combat/` are synthesised by `tools/audio/render_combat_cues.py`, which needs `oggenc`.
They are original project assets.

## Interface, cards and hits

Unchanged files from the Kenney packs.

| File | Pack | File in the pack |
| --- | --- | --- |
| `ui_click.ogg` | Interface Sounds | `click_002.ogg` |
| `card_draw.ogg` | Interface Sounds | `open_002.ogg` |
| `card_play.ogg` | Interface Sounds | `drop_001.ogg` |
| `card_reject.ogg` | Interface Sounds | `error_002.ogg` |
| `resource_gain.ogg` | Interface Sounds | `confirmation_002.ogg` |
| `signature_ready.ogg` | Interface Sounds | `bong_001.ogg` |
| `hit_light.ogg` | Impact Sounds | `impactGeneric_light_001.ogg` |
| `hit_heavy.ogg` | Impact Sounds | `impactPunch_heavy_000.ogg` |
| `barrel_land.ogg` | Impact Sounds | `impactPlank_medium_000.ogg` |
| `barrel_break.ogg` | Impact Sounds | `impactWood_heavy_000.ogg` |

## Status and battle events

Files marked "mixed" were stereo. They were mixed to mono, normalised to about -1.5 dB and encoded again.
The others are unchanged.

| File | Pack | File in the pack | Change |
| --- | --- | --- | --- |
| `status_control.ogg` | Interface Sounds | `question_004.ogg` | None |
| `status_poison.ogg` | Interface Sounds | `drop_003.ogg` | Mixed |
| `faint.ogg` | Interface Sounds | `minimize_006.ogg` | None |
| `critical.ogg` | Impact Sounds | `impactPlate_heavy_000.ogg` | Mixed |
| `shield.ogg` | Interface Sounds | `glass_001.ogg` | None |
| `protect.ogg` | Interface Sounds | `maximize_007.ogg` | None |
| `cast_swish.ogg` | RPG Audio | `cloth4.ogg` | Mixed |
| `battle_draw.ogg` | Impact Sounds | `impactBell_heavy_000.ogg` | Mixed |

## Type hits, evolution, balls and status

Excerpts: silence at the start removed, cut to the main part with a fade-out, mixed to mono, normalised
and encoded as OGG Vorbis at 32 kHz.

| File | Pack | File in the pack |
| --- | --- | --- |
| `types/hit_electric.ogg` | Basic Spell Impacts | `Lightning Spell Impact 3.wav` |
| `types/hit_fire.ogg` | Basic Spell Impacts | `Fire Spell Impact 3.wav` |
| `types/hit_ice.ogg` | Basic Spell Impacts | `Ice Spell Impact 5.wav` |
| `types/hit_water.ogg` | Basic Spell Impacts | `Water Spell Impact 4.wav` |
| `types/hit_poison.ogg` | 8 magic attacks (leohpaz) | `46_Poison_01.wav` |
| `types/hit_ground.ogg` | 8 magic attacks (leohpaz) | `30_Earth_02.wav` |
| `types/hit_flying.ogg` | 8 magic attacks (leohpaz) | `25_Wind_01.wav` |
| `evolution_charge.ogg` | 8 magic attacks (leohpaz) | `45_Charge_05.wav` |
| `evolution.ogg` | 512 Sound Effects | `General Sounds/Positive Sounds/sfx_sounds_powerup2.wav` |
| `ball_open.ogg` | 512 Sound Effects | `General Sounds/Pause Sounds/sfx_sounds_pause4_in.wav` |
| `ball_recall.ogg` | 512 Sound Effects | `General Sounds/Pause Sounds/sfx_sounds_pause4_out.wav` |
| `partner_summon.ogg` | 512 Sound Effects | `Movement/Portals and Transitions/sfx_movement_portal1.wav` |
| `status_buff.ogg` | 8 heals and buffs (leohpaz) | `16_Atk_buff_04.wav` |
| `status_debuff.ogg` | 8 heals and buffs (leohpaz) | `21_Debuff_01.wav` |
| `status_sleep.ogg` | 8 heals and buffs (leohpaz) | `44_Sleep_01.wav` |
| `heal.ogg` | 8 heals and buffs (leohpaz) | `02_Heal_02.wav` |
| `status_burn.ogg` | Basic Spell Impacts | `Fire Spell Impact 1.wav` |

## Source not recorded

No source was written down for these files. Do not reuse them elsewhere until that is settled:
`beam_pressure.ogg`, `blade_lock.ogg`, `projectile_cut.ogg`, `projectile_return.ogg`, `shield_break.ogg`,
`ult_fire_charge.ogg`, `ult_fire_ignite.ogg`, `ult_water_pressure.ogg`.
