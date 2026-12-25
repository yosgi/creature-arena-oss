# Writing and translating the texts of the adventure

<!-- not in the repository: adventure/i18n/fr/ -->

The story is written in Chinese and shown in every language that has a catalogue. Each player
chooses a language on the title page or in the settings, and two friends in one room can use
different ones.

## Translating

No programming is needed. The texts are in `adventure/i18n/en/`, one file for each story or part of
the game. Take one file, tell the others, and fill in the empty `msgstr` lines:

```
#. said by 乔叔
#: server/stories/tide.py
msgid "背包中的蜂蜜面包：{n} / 3"
msgstr "Honey Bread in your bag: {n} / 3"
```

Any text editor works, and so do free programs for PO files such as Poedit. Lines starting with `#`
are notes: who says it, and where it is used. The order of the entries follows the story.

- **Placeholders.** `{n}` or `{name}` is replaced by a number or a name. Keep each one exactly as it is,
  and put it wherever your sentence needs it.
- **Plurals.** `{n} {n|coin|coins}` writes "1 coin" and "3 coins".
- **Names.** `glossary.csv` holds the agreed names of people, places and items. A name must be
  translated as it says there. For a new name, add a row. No two people may share an English name, and
  nobody may have one that a trainer can get at the start (`creatures/roster.py`).
- **Pokémon, moves and types** are already translated in `data/i18n` for the battles and are not in
  these files.
- **`#, fuzzy`** means that the Chinese changed after it was translated; `check` fails while one is left. The old Chinese is
  shown as `#| msgid`. Correct the translation and delete the line with `fuzzy`. Until then,
  players see the Chinese.
- **`msgctxt`** tells two meanings of one word apart.
- Keep button texts short. Write warmly and simply; children play too.

An empty `msgstr` is fine: players see the Chinese text until someone translates it.

```sh
python3 adventure/tools/translations.py status   # what is left in each file
python3 adventure/tools/translations.py check    # finds mistakes; also runs on every pull request
```

To see your work, start the game (`python3 adventure/server/server.py`) and choose the language on
the title page. Restart the server after changing a file.

## Writing a story

Write the line where it is used, in Chinese, with nothing around it:

```python
text = '「拿好线，别回头看我。」'
```

A line with a name or number in it goes through `say`:

```python
from i18n import say

self.notice(i, say('{name}听到了动静！', name=FORMS[key]))
```

Then run `python3 adventure/tools/translations.py sync`, which adds the new texts to the catalogues,
and commit the files it changed. That is all; the English can come later from someone else. Where `sync` marked
an old translation `fuzzy` and you cannot correct it, delete that mark with its `#| msgid` line and empty
the `msgstr`: the entry counts as open again.

- Do not build sentences from pieces with `+` or f-strings, because other languages order them
  differently. Whole sentences, and lines separated by a line break, may be joined with `+`.
  The checker reports the rest.
- For a list of names use `listing(names)`.
- Never compare a shown text. Compare an id or a flag.
- A name chosen by a player is a `Name`, which is never translated. Players' names already are.
- A Chinese string that is an id, not a text, gets the comment `# i18n: skip`.
- Some notices play a sound chosen by their Chinese words (`field/cues.py`). A story in another
  language names the sound itself: `self.notice(i, say('You found a shell.'), cue='itemGet')`.

In the browser, all texts go through `tr` from `web/i18n.js`: `tr('等待{name}…', { name })`. In HTML,
the attribute `data-t` marks an element whose text is translated.

### Writing in English

Put every English line into `say`, also those without a placeholder: `say('Hold the string tight.')`.
`sync` then asks for a Chinese translation in `adventure/i18n/zh/`. Until it exists, Chinese players see the
English line.

## Adding a language

Create a folder such as `adventure/i18n/fr/` with a `language.json`:

```json
{ "name": "Français", "html": "fr", "battle": "en", "plural": "zero_one" }
```

`battle` is the language used in battles, one of those in `data/i18n`. `plural` is one of the rules
at the top of `server/i18n/lines.py`. Run `sync` to create the empty files. The game
offers the language without any change to the code.

## How it works, and why

**The Chinese text is the key.** Writers do not invent names for sentences and can read their own
story. A changed sentence finds its old translation by similarity and marks it `fuzzy`. The
price is that correcting a typo also needs a `sync`.

**Text is translated at the last step, for each player.** Rules, saves and stories only see the source
text. `say` returns an ordinary string that also remembers its template, and
`rooms/room.py` translates a message just before sending it. So no rule can depend on a translation, a
Chinese player gets the same message as without this system, and the two players of a room can use
different languages.

**Saves hold the source text**, in the format they always had. On loading, finished sentences are
matched with the known templates, so that a journal written in one language reads properly in
another. A sentence nobody knows any more stays as it was written.

**Translated names travel with the original** as `who`, or as an extra last item of a row, because
the browser recognises people by their Chinese name. Errors carry a code in `reason`.

**The page reads its language once.** Changing it reloads the page and returns to the room. Both
players of a shared screen use the same language.
