# Code style

These rules keep the codebase easy to read and safe to change. When a rule and
readability disagree, choose readability and say why in the pull request.

## Languages

- GDScript follows the [official style guide](https://docs.godotengine.org/en/stable/tutorials/scripting/gdscript/gdscript_styleguide.html):
  tabs, `snake_case` functions, `PascalCase` types, typed signatures.
- Python follows the [Google Python Style Guide](https://google.github.io/styleguide/pyguide.html).
- JavaScript uses ES modules, two spaces and no semicolons, matching the existing client.

## Comments

- Write comments in plain English. Player-facing text stays in its own language.
- Explain why: a constraint, a unit, an ordering rule, a bug being avoided.
  Do not restate the code.
- Start each module with one to five lines: what it owns and what it does not.
- Document a function when its name and signature do not tell the whole story.
- Keep history in git. No version diaries, review ids, dates or author notes.
- Delete commented-out code.

## Modules

- One module has one responsibility that fits in a single sentence.
- Aim for fewer than 600 lines. Past 1,000, look for a second responsibility.
- Split along behaviour (barrels, cards, evolution), never into `utils` or `part2`.
- Dependencies point one way:
  - `scripts/battle` is pure logic. It never imports views, UI, the app or the network.
  - `scripts/view` and `scripts/ui` read battle state and never change it.
  - `server` and `adventure/server` use the battle core through its public functions.
- When a large file is split, its original path stays as the public entry point.

## Changes

- Do not mix a refactor with a behaviour change.
- Battle results must stay deterministic for the same seed: keep the order of
  random calls, events and iteration.
- Save files and network messages are public formats. Changing one needs a
  migration and a test.
