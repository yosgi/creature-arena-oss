"""How large each form is drawn in the battle, for the picture before it (web/battle_intro.js)."""
import json

from creatures.roster import PROJECT, read

# As in scripts/view/sprite_library.gd (ARENA_BODY_SIZING) and unit_view.gd; compared in tests/test_battle_sizes.py.
SHRUNK = {'articuno': .77, 'dragonair': .72, 'gyarados': .51, 'ho-oh': .64, 'lugia': .64, 'mantine': .89,
          'moltres': .62, 'onix': .82, 'steelix': .68}
WIDTH = {'charizard': .88}
SPRITE, OVERSIZE, OVERSIZED = 2.5, 130, .8


def table():
    """Form -> how many times as large as its picture it is drawn."""
    config = read('data/battle_config.json')
    packs = [read(path) for path in ('data/roster_001_151.json', *read('data/roster_expansions.json')['packs'])]
    creatures = {key: row for pack in (config, *packs) for key, row in pack.get('creatures', {}).items()}
    added = {row['form_id']: row for pack in packs for kind in ('evolution_starters', 'evolution_additions')
             for row in pack.get(kind, {}).values()}
    steps = config['body_scale']['stage_defaults']
    outlines = json.loads((PROJECT/'data/battle_sprite_silhouettes.json').read_text(encoding='utf-8'))
    out = {}
    for form in (form for pack in packs for form in pack.get('forms', ())):
        stage, name = form['stage'], form['sprite_dir'].rstrip('/').split('/')[-1]
        line = creatures.get(form['family_id'], {})
        way = line.get('evolution') or {}
        # A form added to an older line has an entry of its own (steelix, pichu).
        row = added.get(form['id']) or next((row for row in way.get('stages', ()) if row['stage'] == stage), {})
        usual = steps.get(str(way.get('max_stage', 1)), [1])
        drawn = (row.get('visual_scale') or line.get('visual_scale', 1)*usual[min(stage, len(usual))-1])*SHRUNK.get(name, 1)
        wide, tall = (outlines.get(name) or (0, 0))[:2]
        if max(wide*WIDTH.get(name, 1), tall)*drawn*SPRITE > OVERSIZE:
            drawn *= OVERSIZED
        out[form['id']] = round(drawn, 2)
    return out


SIZES = table()
