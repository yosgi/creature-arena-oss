# Canon move library

Generates `data/moves_canon.json` and `data/i18n/moves.json`, and writes learnsets back to
`data/roster_001_100.json`. [Creatures and moves](../../docs/creatures_and_moves.md#moves) describes
sources and mapping rules.

PokéAPI responses are not committed. Cache them outside the repository or in the ignored
`.asset-cache/pokeapi/`:

```bash
C=/path/to/pokeapi_cache
mkdir -p $C/pokemon $C/move
bash tools/moves/fetch.sh pokemon $C/pokemon $(cat tools/moves/forms.txt)
python3 -I tools/moves/learnsets.py $C/pokemon tools/moves/forms.txt /tmp/learnsets_derived.json
bash tools/moves/fetch.sh move $C/move <move api ids...>   # the moves listed in spec_moves.py
python3 -I tools/moves/build_moves.py $C /tmp/learnsets_derived.json tools/moves .
```

`spec_moves.py` (numbers and statuses of each move) and `spec_families.py` (moves per stage) are
maintained by hand. After changing them, run `build_moves.py`, then
`tests/creatures/test_moves_canon.gd` and `tests/creatures/test_roster_100.gd`.
