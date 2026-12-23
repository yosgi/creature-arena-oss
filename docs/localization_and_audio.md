# Localization and audio

## Text

The auto-battler speaks English (`en`) and Simplified Chinese (`zh_CN`). Tables are in `data/i18n/`:

```json
{"en": {"menu.solo": "Solo"}, "zh_CN": {"menu.solo": "单人"}}
```

- `Loc` in `scripts/i18n/loc.gd` looks up keys. `{name}` marks a parameter.
- `AREAS` in that file lists the tables. A new table must be added there.
- Both languages need the same keys and parameters. `tests/app/test_i18n_tables.gd` checks this.
- `tests/app/test_i18n_lint.gd` looks for player-visible text written directly in code.
- Compare ids and error codes in code, never translated text.
- The language never affects a battle, a seed or a network message.

On the first start the game follows the system language. Any Chinese variant gives Chinese, everything
else English.

The font is a subset of Noto Sans SC to keep the download small. After adding Chinese text with new
characters, run `python3 tools/subset_cjk_font.py`. [The font notes](../assets/fonts/README.md) explain
where the source font goes.

The story adventure is written in Chinese and has catalogues of its own; see
[Writing and translating the texts of the adventure](../adventure/docs/translating.md). It takes only the
names of creatures, moves and types from these tables.

## Sound effects

`scripts/audio/sfx_player.gd` plays sounds and `data/sfx_config.json` describes them:

| Section | Content |
| --- | --- |
| `sounds` | File, volume, pitch variation, minimum interval, number at once, priority |
| `move_sounds`, `type_sounds`, `signature_sounds` | Which sound a move, a type or a signature uses |
| `events` | Which sound a battle event uses, and under which conditions |
| `ui` | Interface sounds |
| `mix` | Total voices and how important sounds lower quieter ones |

The player looks for the move first, then the type, then the event. Rules of an identity may name their
own sound in `data/identity/<family>.json`.

Sounds may be dropped but never wait in a queue. A late hit sound is worse than none, and four fighters
would otherwise make noise without pause. Browsers allow sound only after the first tap.

## Music

`data/music_config.json` lists the tracks for the menu, battles and results.
`scripts/audio/music_player.gd` plays them separately from the effects, so players can turn music down
and keep the combat sounds.

The adventure's exploration music is composed live by the browser. `adventure/web/audio.js` starts it;
the modules are in `adventure/web/audio/`.

## Adding a sound

Use only sounds whose licence allows redistribution in a public repository. Add the file, its entry in
the configuration, and its author, link and licence in the source list of its directory:
[effects](../assets/audio/README.md), [moves](../assets/audio/moves/README.md),
[identities](../assets/audio/identity/SOURCES.md) or [music](../assets/audio/music/SOURCES.md).
