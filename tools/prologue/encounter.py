"""One trainer versus one wild individual, using the regular Godot referee."""
from bisect import bisect_right
import math

from bridge import Match
from growth import CURVES, MAX_LEVEL, REQUIREMENTS, SPECIES, scaled_xp


def curve(key):
    # Extra wild families use the game's standard cubic progression.
    return CURVES[SPECIES[key][0] if key in SPECIES else 'medium-fast']


def member(key, level, area):
    levels = curve(key)
    return dict(key=key, form=key, area=area, level=level, xp=levels[level-1],
                floor=levels[level-1], next=levels[level] if level<MAX_LEVEL else None)


def reward(partner, opponent, line):
    """Resolve only the active individual's progress. One level at most per encounter."""
    levels = curve(partner['key'])
    xp, level = partner['xp'], partner['level']
    # The extra wild species have no story XP table. Give rarer opponents a larger yield.
    base = SPECIES.get(opponent['key'], (None, 50+5*opponent['rank']))[1]
    amount = scaled_xp(base, opponent['level'], level)
    cap = levels[level+1]-1 if level+1 < MAX_LEVEL else levels[-1]
    new_xp = min(xp+amount, cap)
    new_level = bisect_right(levels, new_xp)
    stage = min(len(line)-1, sum(n <= new_level for n in REQUIREMENTS))
    # A recruited boss may already exceed the usual level gate for its form.
    if partner.get('form') in line:
        stage = max(stage, line.index(partner['form']))
    return dict(partner, xp=new_xp, level=new_level, form=line[stage],
                floor=levels[new_level-1], next=levels[new_level] if new_level<MAX_LEVEL else None)


class Encounter:
    """对战只分胜负。不在战斗里投球：赢了以后野生伙伴趴在原地，回到野外再投（见 wild.Field.knock_down）。"""
    def __init__(self, partner, target, lineup):
        self.partner = partner
        self.target = target
        self.game = Match([[unit['family']] for unit in lineup], True, opponents=[],
                          gates=[list(REQUIREMENTS),list(REQUIREMENTS)],retry_balls=0)
        # Field evolution happens between fights, never via an in-battle card.
        self.game.spec['field'] = lineup
        self.game.meta['count'] = 1.5
        self.retreating = False
        self.outcome = None
        self.delay = 0
        self.loading = 0

    def meta(self, seat):
        meta = self.game.meta.copy()
        if seat == 1:
            for key in ('loaded','mounted'):
                meta[key] = meta[key][::-1]
        return meta

    def health(self):
        frame = self.game.frame(0)
        if not frame:
            return 1
        unit = frame['state']['units']['opponent_0']
        return max(0,min(1,unit['hp']/max(unit['max_hp'],1)))

    def scene(self):
        return dict(kind='wildFight', key=self.target['key'], level=self.target['level'],
                    hp=math.ceil(self.health()*100), ending=self.outcome)

    def act(self, name, value):
        if self.outcome or self.retreating or self.game.winner:
            return
        if name == 'retreat':
            self.retreating = True
        elif name in ('load','mount','card'):
            self.game.action(0,name,value)

    async def tick(self, rng):
        # Commands are serialized here, never close a child while its pipe is being read.
        if self.outcome:
            self.delay -= .075
            return self.outcome if self.delay <= 0 else None
        if self.retreating:
            return 'retreat'
        if not all(self.game.meta['mounted']):
            self.loading += .075
            if self.loading > 90:
                return 'error'
        else:
            self.loading = 0
        await self.game.tick()
        if self.game.winner:
            self.outcome = {'A':'victory','B':'loss','draw':'draw'}.get(self.game.winner,'error')
            self.delay = .45 if self.outcome!='error' else 0
        return None
