# Asset inventory

This file records where every asset comes from. Licence terms are summarised in [ASSET_LICENSES.md](../ASSET_LICENSES.md). The MIT licence does not cover assets.

## Images

| Location | Content | Author / source | Licence |
| --- | --- | --- | --- |
| `terrain/*.png` | 8 top-down tile atlases, 16, 20 and 32 px | Shade, Kenney, marionline, Spring Spring, Ogrebane. Per-file links: [terrain index](../asset_library/catalog/terrain.csv) | CC0 |
| `effects/spells/` and the copies in `effects/*.png` | 22 pixel spell strips | DevWizard. Per-file links: [effects index](../asset_library/catalog/effects.csv) | CC0 |
| `effects/particles/` | 71 particle textures | Kenney, same index | CC0 |
| `effects/pixelated_lightning.png` | Electric effect | 13rice, [Radial lightning effect](https://opengameart.org/content/radial-lightning-effect) | CC0 |
| `effects/layered/foozle_atlas.png` | 10 magic animations | [Foozle Pixel Magic Effects](https://foozlecc.itch.io/pixel-magic-sprite-effects) | CC0 |
| `props/barrel.png` | Supply barrel strip | Project original, `tools/vfx/gen_barrel_sprite.py` | Project |
| `ui/kenney_fantasy/` | Panel borders | [Kenney Fantasy UI Borders](https://kenney.nl/assets/fantasy-ui-borders) | CC0 |
| `ui/expedition/` | Two menu badges | Project owner's earlier game, with Kenney CC0 glyphs | Project / CC0 |
| `pokemon/<original creature>/` | 55 original creatures, listed below | Project original | Project |
| `../docs/art/*.png` | Contact sheets of the original creatures | Written by the same generators | Project |
| `../adventure/web/world-houses.png`, `world-landscape.png` | Buildings and landscape for the story adventure | Generated with OpenAI Codex by the project owner, added 2026-12-19 | Project, AI-generated |

Trainers, buildings, props and creatures' accessories in the story adventure that are not listed here are drawn by code in `adventure/web/*.js`.

## Original creatures

Each species is rendered from ellipsoid parts by a script in `adventure/tools/art_gen`. The scripts read frame counts and durations from the `AnimData.xml` of an existing species, and do not read any existing sprite image. Running all five generators reproduces the committed files exactly.

| Generator | Count | Species |
| --- | --- | --- |
| `creatures.py` | 14 | capfrog, cragbadger, crimsonhart, emberstag, hollowbadger, mapleling, mistmoth, nestkeeper, orchardgrub, pinecurl, russetail, strawcaw, tapwren, thornbeetle |
| `chapter2.py` | 8 | alleyhound, clockowl, lanewarden, locoshell, origrane, platcat, steamsnail, tinbeetle |
| `chapter3.py` | 12 | barkling, dunedelver, dunemole, elderheart, glyphsnake, groveward, heartsprout, mossback, mossmound, stelewyrm, terracot, terrarch |
| `chapter4.py` | 10 | faceless, hazefox, horolynx, kaleidomoth, lanternshade, lanternwisp, mirrormoth, paperkoi, pendulyn, umbrellow |
| `chapter5.py` | 11 | cablesnake, glitchling, labmouse, nimbray, stormcrest, stormfang, stormray, stormwolf, surgemouse, thundrel, voltfinch |

The reference `AnimData.xml` files are in the optional art package, so install it before you run a generator. The scripts also update `data/battle_sprite_silhouettes.json` and the contact sheets.

## Audio and fonts

| Location | Source tables | Licence |
| --- | --- | --- |
| `audio/` | [audio/README.md](audio/README.md) | CC0, except the leohpaz sounds (**CC BY 4.0**), the project's own cues, and eight sounds without a recorded source |
| `audio/identity/` | [audio/identity/SOURCES.md](audio/identity/SOURCES.md) | CC0 (Kenney) |
| `audio/moves/` | [audio/moves/README.md](audio/moves/README.md) | CC0 |
| `audio/music/` | [audio/music/SOURCES.md](audio/music/SOURCES.md) | Three AI-generated tracks from the project owner; two CC0 result cues |
| `fonts/` | [fonts/README.md](fonts/README.md) | SIL OFL 1.1 |

The leohpaz sounds need credit. The game shows it under Settings, Credits.

## Original packs

`../asset_library/packs/` keeps the unmodified CC0 source archives. Checksums are in `../asset_library/manifest.json`. See [the library notes](../asset_library/README.md).

## Assets that are not included

| Asset | Why | Without it |
| --- | --- | --- |
| 293 Pokémon species, national dex 001 to 251 and 42 forms from Hoenn | From [PMD SpriteCollab](https://github.com/PMDCollab/SpriteCollab), snapshots `d7bec2755646d0ea6ee6027630635b2be62e4788` and `f31f25893fe2358e73bc9582f2de9a445ddaa9ad`. Every `credits.txt` starts with CHUNSOFT. Community licences do not cover Pokémon characters or official artwork. | The auto-battler shows placeholder figures. The story adventure needs the package. |
| `effects/layered/status_atlas.png` | Made from [Cooked FX Pixel](https://the-cooked-works.itch.io/cooked-fx) by The Cooked Works with `tools/vfx/build_status_atlas.py`. The terms allow changed use inside a game and forbid resale, redistribution and repository uploads. The author states that generative AI helped to write the drawing code | Vector effects |
| `effects/layered/hit_atlas.png` | Mixes frames of two packs in grey. `hit_spark` and `hit_crit` come from the [SpritePilot free assets](https://spritepilot.com/free-game-assets) (CC0 1.0). `hit_slash`, `hit_heavy` and `dust_land` come from Cooked FX Pixel, with the terms above | Vector effects |
| `effects/layered/spell_atlas.png` | [reodesuxz Pixel Spell and Magic FX](https://reodesuxz.itch.io/free-pixel-spell-and-magic-fx-sprites-animated-32x32) may be used in games but not redistributed as assets | Vector effects |
| Move Gallery clips | Recordings of the Pokémon sprites | The gallery shows text only |

`tools/fetch_pokemon_reference.sh` and `tools/extract_pmd_snapshot.py` can fetch individual species straight from SpriteCollab. Keep each `credits.txt` with its sprites.
