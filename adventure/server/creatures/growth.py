"""Per-adventure growth. All level and evolution decisions are made by the room.
Caps, evolution levels, attribute growth and legend tiers are in progression.json; this module
reads and applies them.
"""
from bisect import bisect_right
import json
from pathlib import Path

from creatures.roster import PARTNERS

PROGRESSION = json.loads(
    (Path(__file__).resolve().parents[2]/'data/progression.json').read_text(encoding='utf-8'))
# Default evolution levels (first and second evolution); other families are in
# FAMILY_REQUIREMENTS.
REQUIREMENTS = tuple(PROGRESSION['evolution']['default'])
# Families with their own levels, by the key of the base form: {'sproutling': (14, 26)}.
FAMILY_REQUIREMENTS = {k: tuple(v) for k, v in PROGRESSION['evolution']['families'].items()}
# Level cap with 0 or 1 badge.
MAX_LEVEL = 10
# Cap by number of badges (index = badges), and the cap after the championship.
CAP_BY_BADGES = tuple(PROGRESSION['level_cap']['by_badges'])
CHAMPION_CAP = PROGRESSION['level_cap']['champion']
# Highest level the experience curve covers.
LEVEL_LIMIT = max(CHAMPION_CAP, *CAP_BY_BADGES)
GROWTH = PROGRESSION['stat_growth']
# Share of the experience for team members that did not fight.
BENCH_SHARE = PROGRESSION['experience']['bench_share']
assert 0 <= BENCH_SHARE <= 1
LEGEND_TIERS = {k: [tuple(t) for t in v] for k, v in PROGRESSION['legend_tiers'].items()}
assert CAP_BY_BADGES[0] == CAP_BY_BADGES[1] == MAX_LEVEL
assert list(CAP_BY_BADGES) == sorted(CAP_BY_BADGES)


def level_cap(badges, champion=False):
    """Number of badges -> level cap. Beyond the table the last value applies; bad data counts as
    0.
    """
    if champion:
        return CHAMPION_CAP
    if type(badges) is not int or badges < 0:
        badges = 0
    return CAP_BY_BADGES[min(badges, len(CAP_BY_BADGES)-1)]


def requirements(key):
    """Evolution levels of a family (key of its base form), or REQUIREMENTS when it has none of
    its own.
    """
    return FAMILY_REQUIREMENTS.get(key, REQUIREMENTS)


def stat_multiplier(level):
    """Factor on health, attack and defence: +2% per level up to 10, then +1.5% per level, at most
    +48%.
    """
    level = max(1, int(level))
    until = GROWTH['until']
    bonus = GROWTH['step']*(min(level, until)-1) + GROWTH['late_step']*max(0, level-until)
    return round(1+min(bonus, GROWTH['max_bonus']), 6)


def legend_level(key, base, badges):
    """Level of a legend for this number of badges: the last tier that is met, or the place's own
    level.
    """
    level = base
    for need, lv in LEGEND_TIERS.get(key, ()):
        if type(badges) is int and badges >= need:
            level = lv
    return level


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


# The curve runs up to LEVEL_LIMIT; level_cap decides how far a partner may go.
CURVES = {group: tuple(total_xp(group, n) for n in range(1, LEVEL_LIMIT+1))
          for group in {g for g, _ in SPECIES.values()} | {'medium-fast'}}


def thresholds(index):
    # The starter preview on the title page stops at MAX_LEVEL.
    group, _ = SPECIES[PARTNERS[index]['id']]
    return CURVES[group][:MAX_LEVEL]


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
    xp = min(max(xp, 0), curve[-1])
    level = bisect_right(curve, xp)
    stages = PARTNERS[index]['stages']
    gates = evolution_gates(level)[:len(stages)-1]
    return dict(level=level, xp=xp, cap=curve[-1], gates=gates,
                floor=curve[level-1], next=curve[level] if level < MAX_LEVEL else None)
