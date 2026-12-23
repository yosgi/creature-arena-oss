# Creature sprites

This directory tracks only the 55 original creatures of the project. Each has a `credits.txt` that names the generator script, and an `AnimData.xml` in the SpriteCollab format.

The Pokémon species are part of a separate art package and are ignored by Git. Install them from the repository root:

```sh
python3 tools/install_art.py <path-or-repository-url>
```

Sprite sheets have eight rows, one per direction. Frame sizes and counts differ between species, so always read them from `AnimData.xml`. Not every species has `Pain` or `HitGround`; the loader falls back to `Hurt`, `Faint` and finally `Sleep`. See [the asset inventory](../ASSETS.md) for sources.
