#!/usr/bin/env python3
"""Check creature packs of the community and explain what is wrong in plain words.

    python3 tools/check_creatures.py                               # every pack in data/community
    python3 tools/check_creatures.py data/community/mossling.json  # one pack

Needs only Python. It checks what the game needs to load a creature; whether it is fun and fair is
for playing and review. docs/adding_creatures.md describes the format.
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
COMMUNITY = ROOT / 'data/community'
INDEX = ROOT / 'data/roster_expansions.json'
SECTIONS = ('content_version', 'sources', 'default_unlocks', 'forms', 'creatures', 'loadouts', 'moves',
            'ultimate_profiles', 'partner_forms', 'identity', 'text')
OPTIONAL = ('egg_tiers', 'pve_pools', 'partner_profiles', 'vfx_profiles')
ID = re.compile(r'[a-z][a-z0-9_]*')
FIRST_ORIGINAL_DEX = 9000
LANGUAGES = {'en': 'English', 'zh_CN': 'Chinese'}
# Most a creature may have, taken loosely from the existing roster. Beyond it, balance needs a talk.
LIMITS = {'max_hp': (100, 280), 'attack': (8, 20), 'defense': (8, 21), 'speed': (40, 135)}


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8'))


def local(resource):
    return ROOT / str(resource).removeprefix('res://')


class Game:
    """What the game already has: used names, and the values a pack may choose from."""

    def __init__(self, skip=()):
        skip = {Path(p).resolve() for p in skip}
        packs = [read(ROOT / 'data/roster_001_151.json')]
        packs += [read(local(p)) for p in read(INDEX)['packs']
                  if local(p).resolve() not in skip and local(p).is_file()]
        self.forms = {f['id'] for p in packs for f in p.get('forms', [])}
        self.dex = {f['dex']: f['id'] for p in packs for f in p.get('forms', [])}
        self.moves = {m for p in packs for m in p.get('moves', {})}
        moves = [m for p in packs for m in p.get('moves', {}).values()]
        self.kinds = {m['kind'] for m in moves if 'kind' in m}
        self.sounds = {m['sfx'] for m in moves if m.get('sfx')}
        self.effects = {m['vfx_profile'] for m in moves if m.get('vfx_profile')}
        self.effects |= {name for p in packs for name in p.get('vfx_profiles', {})}
        self.types = {f['type'] for p in packs for f in p.get('forms', [])}
        self.patterns = {v for p in packs for v in p.get('ultimate_profiles', {}).values()}
        self.partner = set(read(ROOT / 'data/partner_support.json')['profiles'])
        roles = read(ROOT / 'data/identity/roles.json')
        self.roles, self.stances = set(roles['role_profiles']), set(roles['stances'])


def check(pack, game):
    """Problems of one pack, as sentences. Empty when it is fine."""
    problems = []
    say = problems.append

    def choose(value, known, what):
        if value not in known:
            say(f'{what} is "{value}". Choose one of: {", ".join(sorted(known))}.')

    for section in SECTIONS:
        if section not in pack:
            say(f'The section "{section}" is missing.')
    for section in pack:
        if section not in SECTIONS + OPTIONAL:
            say(f'The section "{section}" is unknown. Is it a typing mistake?')
    if problems:
        return problems

    forms, creatures, moves = pack['forms'], pack['creatures'], pack['moves']
    if not forms or not creatures:
        return ['A pack needs at least one entry in "forms" and one in "creatures".']
    seen = set()
    for form in forms:
        name = form.get('id', '')
        if not ID.fullmatch(name):
            say(f'The form id "{name}" must be lower-case letters, digits and "_".')
        if name in game.forms or name in seen:
            say(f'The form id "{name}" is already taken.')
        seen.add(name)
        dex = form.get('dex')
        if dex in game.dex:
            free = max(max(game.dex), FIRST_ORIGINAL_DEX) + 1
            say(f'{name}: number {dex} belongs to {game.dex[dex]}. The next free one is {free}.')
        if form.get('original') and (not isinstance(dex, int) or dex <= FIRST_ORIGINAL_DEX):
            say(f'{name}: original creatures use numbers above {FIRST_ORIGINAL_DEX}.')
        choose(form.get('type'), game.types, f'{name}: type')
        if form.get('secondary_type'):
            choose(form['secondary_type'], game.types, f'{name}: secondary_type')
        if form.get('family_id') not in creatures:
            say(f'{name}: family_id "{form.get("family_id")}" has no entry in "creatures".')

    for family, creature in creatures.items():
        line = sorted((f for f in forms if f.get('family_id') == family), key=lambda f: f.get('stage', 0))
        wanted = [(f.get('stage'), f.get('id')) for f in line]
        given = [(s.get('stage'), s.get('form_id'))
                 for s in creature.get('evolution', {}).get('stages', [])]
        if [stage for stage, _ in wanted] != list(range(1, len(line) + 1)):
            say(f'{family}: the stages in "forms" must count 1, 2, 3 without gaps.')
        if any(f.get('max_stage') != len(line) for f in line):
            say(f'{family}: max_stage must be {len(line)} in every form.')
        if given != wanted or creature.get('evolution', {}).get('max_stage') != len(line):
            say(f'{family}: evolution.stages must list the same forms and stages as "forms".')
        for key, (low, high) in LIMITS.items():
            value = creature.get(key)
            if not isinstance(value, (int, float)):
                say(f'{family}: {key} must be a number.')
            elif not low <= value <= high:
                say(f'{family}: {key} is {value}. First-stage creatures stay between {low} and {high}.')
        if len(creature.get('moves', [])) != 2:
            say(f'{family}: needs exactly two ordinary moves in "moves".')

    known_moves = game.moves | set(moves)
    for form in forms:
        name = form.get('id')
        loadout = pack['loadouts'].get(name)
        if not loadout:
            say(f'{name}: has no entry in "loadouts" (two moves, signature and partner_skill).')
            continue
        used = [*loadout.get('moves', []), loadout.get('signature'), loadout.get('partner_skill')]
        if len(loadout.get('moves', [])) != 2:
            say(f'{name}: its loadout needs exactly two moves.')
        for move in used:
            if move not in known_moves:
                say(f'{name}: the move "{move}" does not exist. Define it in "moves" or fix its name.')
        partner = pack['partner_forms'].get(name)
        choose(partner, game.partner | set(pack.get('partner_profiles', {})), f'{name}: partner_forms')

    signatures = {loadout.get('signature') for loadout in pack['loadouts'].values()}
    for name, move in moves.items():
        if name in game.moves:
            say(f'The move "{name}" already exists. Use another id, for example with your creature first.')
        choose(move.get('kind'), game.kinds, f'{name}: kind')
        choose(move.get('type'), game.types, f'{name}: type')
        if move.get('vfx_profile') not in game.effects | set(pack.get('vfx_profiles', {})):
            say(f'{name}: vfx_profile "{move.get("vfx_profile")}" does not exist. Copy the one of a move '
                'that looks similar, or define it in "vfx_profiles".')
        if move.get('sfx') and move['sfx'] not in game.sounds:
            say(f'{name}: sfx "{move["sfx"]}" does not exist. Copy the one of a similar move.')
        for key in ('power', 'range', 'windup', 'cooldown'):
            if not isinstance(move.get(key), (int, float)):
                say(f'{name}: {key} must be a number.')
        if name in signatures:
            choose(pack['ultimate_profiles'].get(name), game.patterns, f'{name}: ultimate_profiles')

    identity = pack['identity']
    if identity.get('family_id') not in creatures:
        say('identity.family_id must be the family in "creatures".')
    choose(identity.get('role'), game.roles, 'identity.role')
    for form in forms:
        entry = identity.get('forms', {}).get(form.get('id'))
        if not entry:
            say(f'{form.get("id")}: has no entry in identity.forms.')
        else:
            choose(entry.get('stance'), game.stances, f'{form.get("id")}: stance')
            if entry.get('stage') != form.get('stage'):
                say(f'{form.get("id")}: its stage in identity.forms differs from "forms".')

    keys = [f'pokemon.{f.get("family_id")}.stage{f.get("stage")}' for f in forms]
    keys += [key for name in moves for key in (f'move.{name}', f'move.{name}.desc')]
    for code, language in LANGUAGES.items():
        table = pack['text'].get(code, {})
        for key in keys:
            if not str(table.get(key, '')).strip():
                say(f'The {language} text "{key}" is missing.')

    pools = [family for families in pack.get('egg_tiers', {}).values() for family in families]
    for family in creatures:
        if pools.count(family) + pack['default_unlocks'].count(family) != 1:
            say(f'{family}: list it in exactly one egg_tiers group, so that players can get it.')
    for key in ('species', 'sprites'):
        if not str(pack['sources'].get(key, '')).strip():
            say(f'sources.{key} must say who made it and under which licence.')
    return problems


def check_art(pack):
    """Notes about missing pictures. The game shows a coloured shape until they exist."""
    notes = []
    for form in pack.get('forms', []):
        folder = local(form.get('sprite_dir', ''))
        for file in ('AnimData.xml', 'Walk-Anim.png', 'Idle-Anim.png', 'Attack-Anim.png', 'credits.txt'):
            if not (folder / file).is_file():
                notes.append(f'{form.get("id")}: {folder.relative_to(ROOT)}/{file} does not exist yet.')
    return notes


def main(paths):
    paths = [Path(p).resolve() for p in paths] or sorted(COMMUNITY.glob('*.json'))
    game = Game(skip=paths)
    listed = {local(p).resolve() for p in read(INDEX)['packs']}
    failed = False
    for path in paths:
        try:
            pack = read(path)
            problems = check(pack, game)
        except json.JSONDecodeError as error:
            pack, problems = {}, [f'Not valid JSON, line {error.lineno}: {error.msg}.']
        if path.parent == COMMUNITY and path not in listed:
            problems.append(f'Add "res://data/community/{path.name}" to data/roster_expansions.json.')
        print(f'{path.name}: {"%d problem(s)" % len(problems) if problems else "OK"}')
        for problem in problems:
            print('  -', problem)
        for note in check_art(pack):
            print('  note:', note)
        failed |= bool(problems)
    if not paths:
        print('No community packs yet.')
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
