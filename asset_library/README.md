# Asset library

The original asset packs, with their licence files and editable sources. The game does not load the
archives. Terrain atlases and effect images that it uses have been extracted to `assets/terrain/`,
`assets/effects/spells/` and `assets/effects/particles/`. `catalog/terrain.csv` and `catalog/effects.csv` list
them file by file with their sources.

| Pack | Content | Source |
| --- | --- | --- |
| `roguelike-rpg-pack.zip` | 16×16 maps, props and terrain | [Kenney](https://kenney.nl/assets/roguelike-rpg-pack) |
| `tiny-town.zip` | 16×16 town and field tiles | [Kenney](https://kenney.nl/assets/tiny-town) |
| `pixel-ui-pack.zip` | Pixel buttons, panels and icons | [Kenney](https://kenney.nl/assets/pixel-ui-pack) |
| `ui-pack-pixel-adventure.zip` | More pixel interface parts | [Kenney](https://kenney.nl/assets/ui-pack-pixel-adventure) |
| `particle-pack.zip` | Large particle textures and effect sources | [Kenney](https://kenney.nl/assets/particle-pack) |
| `interface-sounds.zip` | Clicks, confirmations and other interface sounds | [Kenney](https://kenney.nl/assets/interface-sounds) |
| `impact-sounds.zip` | Hits, collisions and landings | [Kenney](https://kenney.nl/assets/impact-sounds) |
| `rpg-audio.zip` | Footsteps, weapons and scene sounds | [Kenney](https://kenney.nl/assets/rpg-audio) |
| `pixelart-spells.zip` | 22 spell images and editable Aseprite files | [DevWizard / OpenGameArt](https://opengameart.org/content/pixel-art-spells) |

The source pages list all packs as **CC0**. The Kenney archives contain a `License.txt`; for the
OpenGameArt pack, see its page. `manifest.json` records checksum, size and number of files of each archive.

## Pokémon sprites

Pokémon sprites come from [PMD SpriteCollab](https://github.com/PMDCollab/SpriteCollab) and are **not** in
this repository. The game uses an [optional art package](../assets/ASSETS.md#assets-that-are-not-included).

`catalog/pmd_snapshot.csv` lists the species and forms of a SpriteCollab snapshot and shows which have
walk, idle and attack images. `pmd_snapshot.json` holds its source, checksum and counts. With a downloaded
archive you can extract one species, for example Eevee:

```sh
python3 tools/extract_pmd_snapshot.py .asset-cache/SpriteCollab-master.zip 0133 assets/pokemon/eevee
```

To rebuild the list from a newer archive:

```sh
python3 tools/index_pmd_snapshot.py .asset-cache/SpriteCollab-master.zip asset_library/catalog/pmd_snapshot.csv
```

Git ignores everything in `assets/pokemon/` except the project's original creatures. SpriteCollab being
public does not transfer any rights to the original game images or to Pokémon characters.
