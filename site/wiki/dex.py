"""Creatures and moves: joins the numbers exported by site/export/dex.gd with the game's texts."""
from collections import defaultdict
from dataclasses import dataclass, field
import json
import re

from wiki import ROOT

EXPORT = ROOT/'build/site/dex.json'
FIRST_ORIGINAL_DEX = 9000
STATS = ('hp', 'attack', 'defense', 'speed')
GENERATIONS = (('kanto', 1, 151), ('johto', 152, 251), ('hoenn', 252, 386),
               ('original', FIRST_ORIGINAL_DEX, 10**6))


def number(value):
    """At most two decimals and no trailing zeros, as in the game."""
    return f'{value:.2f}'.rstrip('0').rstrip('.')


@dataclass
class Move:
    """A move as one form uses it. slot is move, adventure, signature or partner."""
    slot: str
    id: str
    base: str
    tuned: bool
    data: dict

    @property
    def type(self):
        return self.data.get('type', 'normal')

    @property
    def kind(self):
        return self.data.get('kind', '')

    def name(self, texts):
        own = 'move.'+self.id
        return texts.game(own if texts.has(own) else 'move.'+self.base)

    def description(self, texts):
        keys = [f'move.{self.id}.desc', f'move.{self.base}.desc']
        if self.tuned:
            keys.insert(0, f'move.{self.id}.adventure_desc')
        return next((texts.game(key) for key in keys if texts.has(key)), '')

    def kind_name(self, texts):
        key = 'pokedex.move.kind.'+self.kind
        return texts.game(key if texts.has(key) else 'pokedex.move.kind.other')

    def facts(self, texts):
        """The numbers in words, in the order and wording of the in-game Pokédex."""
        data, out = self.data, []

        def add(key, **values):
            out.append(texts.game('pokedex.move.'+key, **values))

        if data.get('power', 0) > 0:
            add('power', value=number(data['power']))
        if data.get('count', 0) > 1:
            add('count', count=int(data['count']))
        if data.get('heal_pct', 0) > 0:
            add('heal', pct=round(data['heal_pct']*100))
        if data.get('shield_reduction', 0) > 0:
            add('guard', pct=round(data['shield_reduction']*100), sec=number(data['seconds']))
        if 'status' in data:
            key = 'status.'+data['status']
            facts = dict(status=texts.game(key) if texts.has(key) else data['status'],
                         sec=number(data['status_seconds']))
            target = 'pokedex.move.status_target.'+data['status_target']
            if data['status_target'] and texts.has(target):
                add('status_target', target=texts.game(target), **facts)
            else:
                add('status', **facts)
        if data.get('terrain'):
            add('terrain', terrain=texts.game('terrain.'+data['terrain']))
        if data.get('range', 0) > 0:
            add('range', value=number(data['range']))
        if self.slot == 'partner':
            add('partner_once')
        elif 'cooldown' in data:
            add('signature_cd' if self.slot == 'signature' else 'cooldown',
                sec=number(data['cooldown']))
        return out


@dataclass
class Creature:
    id: str
    dex: int
    name_key: str
    types: list
    line: list
    released: bool
    role: str
    stance: str
    stats: dict
    moves: list
    weak: list = field(default_factory=list)
    resists: list = field(default_factory=list)

    @property
    def number(self):
        return f'{self.dex:03d}'

    @property
    def original(self):
        return self.dex >= FIRST_ORIGINAL_DEX

    @property
    def generation(self):
        return next(name for name, first, last in GENERATIONS if first <= self.dex <= last)

    def name(self, texts):
        return texts.game(self.name_key)

    def style(self, texts, part):
        """What the game says about playing it. part: playstyle, strength, weakness, counter."""
        key = f'identity.{self.id}.{part}'
        return texts.game(key) if texts.has(key) else ''


@dataclass
class MovePage:
    """Every move that has the same name in both languages, whoever uses it."""
    slug: str
    uses: list  # (Creature, Move)

    @property
    def first(self):
        return self.uses[0][1]

    @property
    def types(self):
        return list(dict.fromkeys(move.type for _, move in self.uses))

    @property
    def kinds(self):
        return list(dict.fromkeys(move.kind for _, move in self.uses))

    @property
    def slots(self):
        return list(dict.fromkeys(move.slot for _, move in self.uses))

    def name(self, texts):
        return self.first.name(texts)


class Dex:
    def __init__(self, export, languages):
        chart = export['type_chart']
        self.types = [t for t in chart]
        self.creatures = [self._creature(row, chart) for row in export['forms']]
        self.by_id = {c.id: c for c in self.creatures}
        self.moves = self._move_pages(languages)
        self.page_of = {(c.id, move.slot, move.id): page
                        for page in self.moves for c, move in page.uses}
        self.stat_max = {s: max(c.stats[s] for c in self.creatures) for s in STATS}

    @classmethod
    def load(cls, languages, path=EXPORT):
        return cls(json.loads(path.read_text(encoding='utf-8')), languages)

    @staticmethod
    def _creature(row, chart):
        moves = [Move(m['slot'], m['id'], m['base'], m['tuned'], m) for m in row['moves']]
        creature = Creature(row['id'], row['dex'], row['name_key'], row['types'], row['line'],
                            row['released'], row['role'], row['stance'], row['stats'], moves)
        for attack, against in chart.items():
            factor = 1
            for own in row['types']:
                factor *= against.get(own, 1)
            if factor > 1:
                creature.weak.append(attack)
            elif factor < 1:
                creature.resists.append(attack)
        return creature

    def _move_pages(self, languages):
        groups = defaultdict(list)
        for creature in self.creatures:
            for move in creature.moves:
                groups[tuple(move.name(texts) for texts in languages)].append((creature, move))
        english = next(n for n, texts in enumerate(languages) if texts.language == 'en')
        pages, taken = [], set()
        for names, uses in sorted(groups.items(), key=lambda item: item[0][english].lower()):
            base = slug = re.sub(r'[^a-z0-9]+', '-', names[english].lower()).strip('-')
            count = 1
            while slug in taken:
                count += 1
                slug = f'{base}-{count}'
            taken.add(slug)
            pages.append(MovePage(slug, uses))
        return pages
