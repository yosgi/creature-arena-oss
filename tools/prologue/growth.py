"""Per-adventure growth. All level and evolution decisions are made by the room.

等级上限、进化门槛、属性成长和传说档位都写在 progression.json，这里只负责读表和计算。
"""
import json
from bisect import bisect_right
from pathlib import Path
from roster import PARTNERS

PROGRESSION = json.loads((Path(__file__).resolve().parent/'progression.json').read_text(encoding='utf-8'))
# 已有家族的进化门槛（第一次、第二次进化的等级）。新家族见 FAMILY_REQUIREMENTS。
REQUIREMENTS = tuple(PROGRESSION['evolution']['default'])
# 新家族按基础形态的物种键单独配置，如 {'sproutling': (14, 26)}。
FAMILY_REQUIREMENTS = {k: tuple(v) for k, v in PROGRESSION['evolution']['families'].items()}
# 0–1 枚徽章时的等级上限，也是旧线性剧情（Collection）的上限：首小时手感不变。
MAX_LEVEL = 10
# 按徽章数的上限表（下标 = 徽章数），以及四天王通关后的上限。
CAP_BY_BADGES = tuple(PROGRESSION['level_cap']['by_badges'])
CHAMPION_CAP = PROGRESSION['level_cap']['champion']
# 经验曲线算到的最高等级。
LEVEL_LIMIT = max(CHAMPION_CAP, *CAP_BY_BADGES)
GROWTH = PROGRESSION['stat_growth']
# 同队没上场的伙伴拿全额经验的这个比例（「跟队经验」）。
BENCH_SHARE = PROGRESSION['experience']['bench_share']
assert 0 <= BENCH_SHARE <= 1
LEGEND_TIERS = {k: [tuple(t) for t in v] for k, v in PROGRESSION['legend_tiers'].items()}
assert CAP_BY_BADGES[0] == CAP_BY_BADGES[1] == MAX_LEVEL
assert list(CAP_BY_BADGES) == sorted(CAP_BY_BADGES)


def level_cap(badges, champion=False):
    """已获徽章数 → 等级上限。超出表尾按最后一档；坏数据按 0 枚算。"""
    if champion:
        return CHAMPION_CAP
    if type(badges) is not int or badges < 0:
        badges = 0
    return CAP_BY_BADGES[min(badges, len(CAP_BY_BADGES)-1)]


def requirements(key):
    """该家族（基础形态的物种键）的进化门槛。没单独配置的用 REQUIREMENTS。"""
    return FAMILY_REQUIREMENTS.get(key, REQUIREMENTS)


def stat_multiplier(level):
    """等级带来的生命、攻击、防御倍率。10 级以内每级 +2%（和原来一样），之后每级 +1.5%，加成封顶 +48%。"""
    level = max(1, int(level))
    until = GROWTH['until']
    bonus = GROWTH['step']*(min(level, until)-1) + GROWTH['late_step']*max(0, level-until)
    return round(1+min(bonus, GROWTH['max_bonus']), 6)


def legend_level(key, base, badges):
    """传说按徽章档位的等级：满足的最后一档；一档都不满足就是地点原本的等级。"""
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


# 经验曲线一直算到 LEVEL_LIMIT。能不能升上去由上限（level_cap）决定，不由曲线长度决定。
CURVES = {group: tuple(total_xp(group,n) for n in range(1,LEVEL_LIMIT+1))
          for group in {g for g,_ in SPECIES.values()} | {'medium-fast'}}


def thresholds(index):
    # 旧线性剧情的成长册仍然只到 MAX_LEVEL 级。
    group,_ = SPECIES[PARTNERS[index]['id']]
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
