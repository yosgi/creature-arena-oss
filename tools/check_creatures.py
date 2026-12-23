#!/usr/bin/env python3
"""Check creature packs of the community and explain what is wrong in plain words.

    python3 tools/check_creatures.py                               # every pack in data/community
    python3 tools/check_creatures.py data/community/mossling.json  # one pack

Needs only Python. It checks what the game needs to load a creature; whether it is fun and fair is
for playing and review. docs/adding_creatures.md describes the format.
"""
import json
import math
import re
import sys
from functools import lru_cache
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
COMMUNITY = ROOT / 'data/community'
INDEX = ROOT / 'data/roster_expansions.json'
# Its ids and number stay reserved, because the tests load it next to the real packs.
EXAMPLE = ROOT / 'docs/examples/community/mossling.json'
SECTIONS = ('content_version', 'sources', 'default_unlocks', 'forms', 'creatures', 'loadouts', 'moves',
            'ultimate_profiles', 'partner_forms', 'identity', 'text')
OPTIONAL = ('egg_tiers', 'pve_pools', 'partner_profiles', 'vfx_profiles')
ID = re.compile(r'[a-z][a-z0-9_]*')
FIRST_ORIGINAL_DEX = 9000
# Files with moves every creature may use, besides those defined in packs.
SHARED_MOVES = ('battle_config.json', 'moves_canon.json', 'curated_moves.json')
LISTS = ('default_unlocks', 'forms')  # every other section is an object
# What a kind of move cannot work without, besides power and times.
NEEDS = {'dash': ['dash_speed'], 'heal': ['heal_pct'], 'guard': ['shield_reduction', 'duration'],
         'status': ['duration'], 'protect': ['duration']}
WITH_STATUS = ('status', 'protect')
# Kinds that do damage. A creature with none among its two moves would only stand there.
ATTACKS = ('projectile', 'melee', 'volley', 'dash')
LANGUAGES = {'en': 'English', 'zh_CN': 'Chinese'}
# Most a creature may have, taken loosely from the existing roster. Beyond it, balance needs a talk.
LIMITS = {'max_hp': (100, 280), 'attack': (8, 20), 'defense': (8, 21), 'speed': (40, 135)}


@lru_cache(maxsize=None)
def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8'))


def read_pack(path):
    """A pack without mistakes in its JSON, or None: its own check reports them."""
    try:
        pack = read(path)
    except (OSError, ValueError):
        return None
    return None if shape(pack) else pack


def number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)


def local(resource):
    return ROOT / str(resource).removeprefix('res://')


class Game:
    """What the game already has: used names, and the values a pack may choose from."""

    def __init__(self, skip=None, also=()):
        """skip is the pack to be checked, also more packs it must not collide with."""
        listed = [p.resolve() for p in map(local, read(INDEX)['packs'])]
        packs = [read(ROOT / 'data/roster_001_151.json')]
        packs += [read(p) for p in listed if p.parent != COMMUNITY and p != skip]
        # Other contributions only count as taken names and numbers. What is allowed comes from the
        # game, so that two packs with the same mistake do not approve each other.
        others = dict.fromkeys(p for p in [*listed, EXAMPLE, *(p.resolve() for p in also)]
                               if p != skip and (p.parent == COMMUNITY or p not in listed))
        others = [pack for p in others if (pack := read_pack(p))]
        shared = [read(ROOT / 'data' / name)['moves'] for name in SHARED_MOVES]
        forms = [f for p in [*packs, *others] for f in p.get('forms', [])]
        self.forms = {f['id'] for f in forms if f.get('id')}
        self.dex = {f['dex']: f.get('id') for f in forms if isinstance(f.get('dex'), int)}
        tables = [*shared, *(p.get('moves', {}) for p in packs)]
        self.moves = {name for table in tables for name in table}
        moves = [move for table in tables for move in table.values()]
        self.taken = self.moves | {name for p in others for name in p.get('moves', {})}
        self.move_kinds = {name: move.get('kind') for table in tables for name, move in table.items()}
        self.power = max(m.get('power', 0) for m in moves)
        config = read(ROOT / 'data/battle_config.json')
        self.statuses, self.types = set(config['statuses']), set(config['type_chart'])
        self.tiers = {'egg_tiers': set(read(ROOT / 'data/egg_pools.json')['tiers']),
                      'pve_pools': {tier for p in packs for tier in p.get('pve_pools', {})}}
        self.kinds = {m['kind'] for m in moves if 'kind' in m}
        self.sounds = set(read(ROOT / 'data/sfx_config.json')['sounds'])
        self.sounds |= {m['sfx'] for m in moves if m.get('sfx')}
        self.effects = set(read(ROOT / 'data/vfx_profiles.json')['profiles'])
        self.effects |= {name for p in packs for name in p.get('vfx_profiles', {})}
        self.patterns = set(read(ROOT / 'data/ultimate_profiles.json')['moves'].values())
        self.patterns |= {v for p in packs for v in p.get('ultimate_profiles', {}).values()}
        self.partner = set(read(ROOT / 'data/partner_support.json')['profiles'])
        roles = read(ROOT / 'data/identity/roles.json')
        self.roles, self.stances = set(roles['role_profiles']), set(roles['stances'])
        rules = [rule for path in (ROOT / 'data/identity').glob('*.json')
                 for rule in identity_rules(read(path))]
        self.triggers = {rule['trigger']['on'] for _, rule in rules}
        self.reactions = {effect['do'] for _, rule in rules for effect in rule['effects']}


def identity_rules(identity):
    """(name, rule) of every rule in an identity file."""
    return [(name, rule) for name, entry in identity.get('identities', {}).items()
            for rule in entry.get('rules', [])]


def shape(pack):
    """Sections of the wrong JSON type. The other checks rely on these types."""
    if not isinstance(pack, dict):
        return ['The file must hold one JSON object: { … }.']
    problems = []

    def expect(value, kind, what):
        if not isinstance(value, kind):
            problems.append(f'{what} must be {"a list [ … ]" if kind is list else "an object { … }"}.')
            return False
        return True

    for section, value in pack.items():
        if section == 'content_version' or section not in SECTIONS + OPTIONAL:
            continue
        if not expect(value, list if section in LISTS else dict, f'"{section}"'):
            continue
        if section == 'forms':
            for form in value:
                expect(form, dict, 'Each entry of "forms"')
        elif section in ('creatures', 'loadouts', 'moves', 'text', 'vfx_profiles'):
            for name, entry in value.items():
                if expect(entry, dict, f'{section}.{name}') and section in ('creatures', 'loadouts'):
                    expect(entry.get('moves', []), list, f'{section}.{name}.moves')
        elif section in ('egg_tiers', 'pve_pools'):
            for tier, families in value.items():
                expect(families, list, f'{section}.{tier}')
    if problems:
        return problems
    for family, creature in pack.get('creatures', {}).items():
        if expect(creature.get('evolution', {}), dict, f'creatures.{family}.evolution'):
            stages = creature.get('evolution', {}).get('stages', [])
            if expect(stages, list, f'creatures.{family}.evolution.stages'):
                for stage in stages:
                    expect(stage, dict, f'Each stage of {family}')
    identity = pack.get('identity', {})
    for key in ('forms', 'identities'):
        if expect(identity.get(key, {}), dict, f'identity.{key}'):
            for name, entry in identity.get(key, {}).items():
                expect(entry, dict, f'identity.{key}.{name}')
    if problems:
        return problems
    for name, entry in identity.get('identities', {}).items():
        if expect(entry.get('rules', []), list, f'identity.identities.{name}.rules'):
            for rule in entry.get('rules', []):
                if expect(rule, dict, f'Each rule of {name}'):
                    expect(rule.get('trigger'), dict, f'{name}: "trigger"')
                    if expect(rule.get('effects'), list, f'{name}: "effects"'):
                        for effect in rule['effects']:
                            expect(effect, dict, f'{name}: each effect')
    return problems or [f'{what} must be text in quotes.' for what, value in names(pack)
                        if value is not None and not isinstance(value, str)]


def names(pack):
    """(where, value) of everything that names something else: an id, a type, a sound."""
    for place, form in enumerate(pack.get('forms', []), 1):
        for key in ('id', 'type', 'secondary_type', 'family_id', 'sprite_dir'):
            yield f'{key} of form {place}', form.get(key)
    for name, loadout in pack.get('loadouts', {}).items():
        for move in [*loadout.get('moves', []), loadout.get('signature'), loadout.get('partner_skill')]:
            yield f'Each move of {name}', move
    for name, move in pack.get('moves', {}).items():
        for key in ('kind', 'type', 'vfx_profile', 'sfx', 'status'):
            yield f'{name}: {key}', move.get(key)
    for section in ('ultimate_profiles', 'partner_forms', 'sources'):
        for name, value in pack.get(section, {}).items():
            yield f'{section}.{name}', value
    for section in ('egg_tiers', 'pve_pools'):
        for tier, families in pack.get(section, {}).items():
            for family in families:
                yield f'Each entry of {section}.{tier}', family
    identity = pack.get('identity', {})
    for key in ('family_id', 'role'):
        yield f'identity.{key}', identity.get(key)
    for name, entry in identity.get('forms', {}).items():
        yield f'{name}: stance', entry.get('stance')
    for name, rule in identity_rules(identity):
        yield f'identity rule {name}: trigger "on"', rule['trigger'].get('on')
        for effect in rule['effects']:
            yield f'identity rule {name}: effect "do"', effect.get('do')


def check(pack, game):
    """Problems of one pack, as sentences. Empty when it is fine."""
    problems = shape(pack)
    if problems:
        return problems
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
        name = str(form.get('id', ''))
        if not ID.fullmatch(name):
            say(f'The form id "{name}" must be lower-case letters, digits and "_".')
        if name in game.forms or name in seen:
            say(f'The form id "{name}" is already taken.')
        seen.add(name)
        dex = form.get('dex')
        if not isinstance(dex, int) or isinstance(dex, bool):
            say(f'{name}: dex must be a whole number.')
        elif dex in game.dex:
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
        line = [f for f in forms if f.get('family_id') == family]
        if not all(isinstance(f.get('stage'), int) for f in line):
            say(f'{family}: stage must be a whole number in every form.')
            continue
        line.sort(key=lambda f: f['stage'])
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
            if not number(value):
                say(f'{family}: {key} must be a number.')
            elif not low <= value <= high:
                say(f'{family}: {key} is {value}. First-stage creatures stay between {low} and {high}.')
        if len(creature.get('moves', [])) != 2:
            say(f'{family}: needs exactly two ordinary moves in "moves".')

    known_moves = game.moves | set(moves)
    kinds = game.move_kinds | {name: move.get('kind') for name, move in moves.items()}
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
        if loadout.get('moves') and not any(kinds.get(m) in ATTACKS for m in loadout['moves']):
            say(f'{name}: at least one of its two moves must do damage ({", ".join(ATTACKS)}).')
        if loadout.get('signature') in known_moves and kinds.get(loadout['signature']) != 'signature':
            say(f'{name}: the move "{loadout["signature"]}" is its signature, so its kind must be "signature".')
        partner = pack['partner_forms'].get(name)
        choose(partner, game.partner | set(pack.get('partner_profiles', {})), f'{name}: partner_forms')

    signatures = {loadout.get('signature') for loadout in pack['loadouts'].values()}
    for name, move in moves.items():
        if name in game.taken:
            say(f'The move "{name}" already exists. Use another id, for example with your creature first.')
        choose(move.get('kind'), game.kinds, f'{name}: kind')
        choose(move.get('type'), game.types, f'{name}: type')
        if move.get('vfx_profile') not in game.effects | set(pack.get('vfx_profiles', {})):
            say(f'{name}: vfx_profile "{move.get("vfx_profile")}" does not exist. Copy the one of a move '
                'that looks similar, or define it in "vfx_profiles".')
        if move.get('sfx') and move['sfx'] not in game.sounds:
            say(f'{name}: sfx "{move["sfx"]}" does not exist. Copy the one of a similar move.')
        for key in ['power', 'range', 'windup', 'cooldown', *NEEDS.get(move.get('kind'), [])]:
            if not number(move.get(key)):
                say(f'{name}: {key} must be a number.')
            elif move[key] < 0:
                say(f'{name}: {key} must not be negative.')
        if number(move.get('power')) and move['power'] > game.power:
            say(f'{name}: power is {move["power"]}. The strongest move of the game has {game.power}.')
        if move.get('kind') in WITH_STATUS or move.get('status'):
            choose(move.get('status'), game.statuses, f'{name}: status')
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

    for name, rule in identity_rules(identity):
        choose(rule['trigger'].get('on'), game.triggers, f'identity rule {name}: trigger "on"')
        for effect in rule['effects']:
            choose(effect.get('do'), game.reactions, f'identity rule {name}: effect "do"')

    keys = [f'pokemon.{f.get("family_id")}.stage{f.get("stage")}' for f in forms]
    keys += [key for name in moves for key in (f'move.{name}', f'move.{name}.desc')]
    for code, language in LANGUAGES.items():
        table = pack['text'].get(code, {})
        for key in keys:
            if not str(table.get(key, '')).strip():
                say(f'The {language} text "{key}" is missing.')

    for section, tiers in game.tiers.items():
        for tier, families in pack.get(section, {}).items():
            choose(tier, tiers, f'A group in {section}')
            for family in families:
                if family not in creatures:
                    say(f'{section}.{tier}: "{family}" is not in "creatures".')
    if pack['default_unlocks']:
        say('"default_unlocks" must stay empty. New creatures hatch from eggs: use "egg_tiers".')
    pools = [family for families in pack.get('egg_tiers', {}).values() for family in families]
    for family in creatures:
        if pools.count(family) != 1:
            say(f'{family}: list it in exactly one egg_tiers group, so that players can get it.')
    for key in ('species', 'sprites'):
        if not str(pack['sources'].get(key, '')).strip():
            say(f'sources.{key} must say who made it and under which licence.')
    return problems


def check_art(pack):
    """Notes about missing pictures. The game shows a coloured shape until they exist."""
    notes = []
    for form in pack.get('forms', []):
        folder = local(form.get('sprite_dir', '')).resolve()
        if not folder.is_relative_to(ROOT / 'assets/pokemon'):
            notes.append(f'{form.get("id")}: sprite_dir must be a folder in res://assets/pokemon/.')
            continue
        for file in ('AnimData.xml', 'Walk-Anim.png', 'Idle-Anim.png', 'Attack-Anim.png', 'credits.txt'):
            if not (folder / file).is_file():
                notes.append(f'{form.get("id")}: {folder.relative_to(ROOT)}/{file} does not exist yet.')
    return notes


def main(paths):
    paths = [Path(p).resolve() for p in paths] or sorted(COMMUNITY.glob('*.json'))
    listed = {local(p).resolve() for p in read(INDEX)['packs']}
    failed = False
    for path in paths:
        try:
            pack = read(path)
            problems = check(pack, Game(skip=path, also=paths))
        except json.JSONDecodeError as error:
            pack, problems = {}, [f'Not valid JSON, line {error.lineno}: {error.msg}.']
        except UnicodeDecodeError:
            pack, problems = {}, ['The file must be saved as UTF-8.']
        if path.parent == COMMUNITY and path not in listed:
            problems.append(f'Add "res://data/community/{path.name}" to data/roster_expansions.json.')
        print(f'{path.name}: {"%d problem(s)" % len(problems) if problems else "OK"}')
        for problem in problems:
            print('  -', problem)
        for note in [] if shape(pack) else check_art(pack):
            print('  note:', note)
        failed |= bool(problems)
    if not paths:
        print('No community packs yet.')
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
