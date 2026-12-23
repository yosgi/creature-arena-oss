"""Places, people and travel skills of the story adventure, read from its server code."""
from dataclasses import dataclass, field
import sys

from wiki import ROOT

sys.path.insert(0, str(ROOT/'adventure/server'))
from activities import shop, skills  # noqa: E402
from creatures.field_data import CATALOG, HABITATS  # noqa: E402
from field.wild import WORLD  # noqa: E402
from i18n.catalog import SOURCE, battle_names, translate  # noqa: E402
from stories import people  # noqa: E402
from world.regions import OUTDOORS, REGION_IDS, Z  # noqa: E402
from world.titles import TITLES  # noqa: E402
from world.zones import ROADWORKS  # noqa: E402


@dataclass
class Person:
    id: str
    name: str
    line: str
    look: object  # as in stories/people.py: a number, [number, outfit], '@drawing' or a form id
    form: str = ''  # set when this is a creature
    moments: list = field(default_factory=list)


@dataclass
class Episode:
    """One place with a story, in the order players usually reach them."""
    id: str
    number: int
    place: str
    title: str
    hint: str
    people: list
    wild: list  # form ids


@dataclass
class TravelSkill:
    id: str
    name: str
    obstacle: str
    types: list
    forms: list  # single species that can do it besides the types


@dataclass
class Gear:
    name: str
    price: int
    text: str


class Story:
    def __init__(self, language):
        def words(value):
            return value if language == SOURCE else translate(value, language)

        places = words(list(WORLD['zones']))
        cards = words(people.catalog())
        titles = words({key: dict(title=row['title'], hint=row['hint'])
                        for key, row in TITLES.items()})
        self.cast = {}
        for key, card in cards.items():
            look = card['look']
            form = look if isinstance(look, str) and look[0] != '@' else ''
            person = Person(key, card['name'], card['line'], look, form,
                            list(dict.fromkeys(card['moments'])))
            self.cast.setdefault(card['zone'], []).append(person)
        zones = [z for z in people.ROUTE if REGION_IDS[z] in TITLES]
        zones += [Z(key) for key in TITLES if Z(key) not in zones]
        self.homes = self._homes()
        self.episodes = [
            Episode(REGION_IDS[z], n, places[z], titles[REGION_IDS[z]]['title'],
                    titles[REGION_IDS[z]]['hint'], self.cast.get(z, []),
                    [form for form, home in self.homes.items() if z in home])
            for n, z in enumerate(zones, 1)]
        self.elsewhere = [(places[z], group) for z, group in self.cast.items() if z not in zones]
        self.places = dict(enumerate(places))
        # 怪力 is also the Chinese name of Machamp, so look among the moves first.
        moves = {} if language == SOURCE else battle_names(language)['move']
        self.skills = [TravelSkill(key, moves.get(row['move']) or words(row['move']),
                                   words(row['thing']), row['types'], row['species'])
                       for key, row in skills.SKILLS.items()]
        self.gear = [Gear(*row) for row in words([list(row) for row in shop.OUTFITS.values()])]

    @staticmethod
    def _homes():
        """{form: open zones where it lives in the wild}"""
        names = list(WORLD['zones'])
        homes = {}
        for zone, forms in HABITATS:
            z = names.index(zone)
            if z < OUTDOORS and z not in ROADWORKS:
                for form in forms.split():
                    homes.setdefault(form, []).append(z)
        return homes

    def skills_of(self, form):
        """Names of the travel skills this form can use."""
        if form not in CATALOG:
            return []
        return [skill.name for skill in self.skills if skills.able(form, skill.id)]

    def places_of(self, form):
        return [self.places[z] for z in dict.fromkeys(self.homes.get(form, []))]
