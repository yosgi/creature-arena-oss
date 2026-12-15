"""Prologue invitations. Use the same starter form and evolution art as BattleSim."""
import json
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[2]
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
        roster.append(dict(stages=stages, id=first['id'], name=first['name_zh'], type=first['type'], final=last['name_zh']))
    assets = {f['sprite_dir'].split('/')[-1] for family in (*FAMILIES, 'zubat', 'magikarp')
              for f in forms[family]}
    return roster, sorted(assets | {'kangaskhan'})


PARTNERS, ASSETS = catalog()


def valid(picks):
    return (isinstance(picks, list) and 1 <= len(picks) <= 3
            and all(type(i) is int and 0 <= i < len(FAMILIES) for i in picks)
            and len(set(picks)) == len(picks))


def battle_team(player):
    team = player['team']
    if not valid(team) or set(team) != set(player['owned']):
        raise ValueError('Invalid prologue team')
    return [FAMILIES[i] for i in team]


if __name__ == '__main__':
    print(' '.join(ASSETS))
