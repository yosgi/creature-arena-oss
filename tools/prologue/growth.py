"""Per-adventure growth. All level and evolution decisions are made by the room."""
from bisect import bisect_right
from roster import PARTNERS

REQUIREMENTS = (5, 10)
MAX_LEVEL = 10

# Base form: (growth group, base experience yield). PokeAPI data/v2/csv/
# pokemon_species.csv, growth_rates.csv and pokemon.csv. Pikachu's line starts at Pichu.
SPECIES = {
    'charmander': ('medium-slow', 62), 'squirtle': ('medium-slow', 63),
    'bulbasaur': ('medium-slow', 64), 'cyndaquil': ('medium-slow', 62),
    'totodile': ('medium-slow', 63), 'chikorita': ('medium-slow', 64),
    'torchic': ('medium-slow', 62), 'mudkip': ('medium-slow', 62),
    'treecko': ('medium-slow', 62), 'pichu': ('medium-fast', 41),
    'eevee': ('medium-fast', 65), 'dratini': ('slow', 60),
    'ralts': ('slow', 40), 'gastly': ('medium-slow', 62),
    'growlithe': ('slow', 70), 'psyduck': ('medium-fast', 64),
    'mareep': ('medium-slow', 56), 'larvitar': ('slow', 60),
    'zubat': ('medium-fast', 49), 'magikarp': ('slow', 40),
}

# The same encounter defines the referee's roster, its gates and the reward.
ENCOUNTERS = {
    'rescue': (('zubat', 2), ('magikarp', 3)),
    'gym': (('growlithe', 4), ('mareep', 4)),
    'post': (('torchic', 4), ('mudkip', 4)),
    'orchardBattle': (('psyduck', 5), ('chikorita', 5)),
}


def total_xp(group, level):
    if level == 1:
        return 0
    if group == 'medium-fast':
        return level**3
    if group == 'medium-slow':
        return 6*level**3//5 - 15*level**2 + 100*level - 140
    if group == 'slow':
        return 5*level**3//4
    raise ValueError(group)


CURVES = {group: tuple(total_xp(group,n) for n in range(1,MAX_LEVEL+1))
          for group in {g for g,_ in SPECIES.values()}}


def thresholds(index):
    group,_ = SPECIES[PARTNERS[index]['id']]
    return CURVES[group]


def experience(species, opponent_level, level):
    # Gen VII+ scaled battle XP, participating trainer, no item or trade bonuses.
    return scaled_xp(SPECIES[species][1], opponent_level, level)


def scaled_xp(base, opponent_level, level):
    ratio = (2*opponent_level+10)/(opponent_level+level+10)
    return int(base*opponent_level/5 * ratio**2.5) + 1


def evolution_gates(level):
    return [n if n > level else 0 for n in REQUIREMENTS]


def describe(index, xp):
    curve = thresholds(index)
    xp = min(max(xp,0),curve[-1])
    level = bisect_right(curve, xp)
    stages = PARTNERS[index]['stages']
    gates = evolution_gates(level)[:len(stages)-1]
    return dict(level=level, xp=xp, cap=curve[-1], gates=gates,
                floor=curve[level-1], next=curve[level] if level<MAX_LEVEL else None)


class Collection:
    def __init__(self):
        self.records = {}

    def earn(self, team, amount):
        for index in team:
            xp = self.records.get(index, {}).get('xp', 0)
            self.records[index] = describe(index, xp + amount)
