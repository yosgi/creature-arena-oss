"""Prologue invitations. Use the same starter form and evolution art as BattleSim."""
import json
from secrets import choice
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[3]
# The eight trainer looks alternate male/female, including the four
# original variants (indices 4–7). The same pools are exposed to the client.
TRAINER_NAMES = (
    ('逸辰', '泽宇', '浩然', '明轩', '景然', '子墨', '星野', '远舟', '承泽', '林枫', '阿曜', '阿澈'),
    ('诗涵', '雨桐', '沐瑶', '若曦', '晓琳', '清妍', '雅宁', '星语', '晴儿', '小薇', '小雪', '月瑶'),
)


def trainer_name(look, exclude=()):
    names = [name for name in TRAINER_NAMES[look % 2] if name not in exclude]
    return choice(names or TRAINER_NAMES[look % 2])


FAMILIES = (
    'charmander', 'squirtle', 'bulbasaur', 'cyndaquil', 'totodile', 'chikorita',
    'torchic', 'mudkip', 'treecko', 'pikachu', 'eevee', 'dratini',
    'ralts', 'gastly', 'growlithe', 'psyduck', 'mareep', 'larvitar',
)


def read(file):
    return json.loads((PROJECT / file.removeprefix('res://')).read_text())


def catalog():
    active = set(read('data/adventure_roster.json'))
    forms, starters = {}, {}
    for file in ['data/roster_001_151.json', *read('data/roster_expansions.json')['packs']]:
        pack = read(file)
        for form in pack.get('forms', []):
            forms.setdefault(form['family_id'], []).append(form)
        for family, starter in pack.get('evolution_starters', {}).items():
            starters[family] = starter['form_id']
    roster = []
    for family in FAMILIES:
        if family not in active:
            raise ValueError(f'Unavailable family {family}')
        first = next(f for f in forms[family] if f['id'] == starters.get(family, family))
        last = max(forms[family], key=lambda f: f['stage'])
        line = sorted(forms[family], key=lambda f: f['stage'])
        stages = [first['name_zh']] + [f['name_zh'] for f in line if f != first]
        roster.append(dict(stages=stages, id=first['id'], name=first['name_zh'], type=first['type'],
                           final=last['name_zh']))
    assets = {f['sprite_dir'].split('/')[-1] for family in (*FAMILIES, 'zubat', 'magikarp')
              for f in forms[family]}
    return roster, sorted(assets | {'kangaskhan'})


PARTNERS, ASSETS = catalog()


def valid(picks):
    return (isinstance(picks, list) and len(picks) == 1
            and type(picks[0]) is int and 0 <= picks[0] < len(FAMILIES))
