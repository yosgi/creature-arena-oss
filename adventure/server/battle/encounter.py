"""One trainer versus one wild individual, using the regular Godot referee."""
from bisect import bisect_right
import math
from secrets import randbelow

from battle.bridge import Match
from creatures.growth import CURVES, MAX_LEVEL, REQUIREMENTS, SPECIES, scaled_xp, requirements


def curve(key):
    # Extra wild families use the game's standard cubic progression.
    return CURVES[SPECIES[key][0] if key in SPECIES else 'medium-fast']


def member(key, level, area, cap=MAX_LEVEL):
    levels = curve(key)
    mon = dict(key=key, form=key, area=area, level=level, xp=levels[level-1],
               floor=levels[level-1], next=levels[level] if level<cap else None)
    return with_evolution_roll(mon)


EEVEE_EVOLUTIONS = ('vaporeon', 'jolteon', 'flareon', 'espeon', 'umbreon')


def with_evolution_roll(mon):
    # 每只伊布预先抽取一次，令成长预览和实际结算一致，读档也不重抽。
    if mon.get('key') == 'eevee' and mon.get('form') == 'eevee' and 'evolution_roll' not in mon:
        return dict(mon, evolution_roll=randbelow(100))
    return mon


def capped(mon, cap):
    """上限变了（拿到新徽章）以后，重算「下一级所需经验」。经验和等级本身不动。"""
    levels = curve(mon.get('key'))
    level = mon.get('level')
    if type(level) is not int or not 1 <= level <= len(levels):
        return mon
    return dict(with_evolution_roll(mon), next=levels[level] if level<min(cap, len(levels)) else None)


def reward(partner, opponent, line, cap=MAX_LEVEL, share=1):
    """Resolve only the active individual's progress. One level at most per encounter.

    cap：这位训练家当前的等级上限（按徽章数，见 growth.level_cap）。已经超过上限的（招来的传说）不再涨经验。
    进化门槛按家族配置（growth.requirements），已有家族仍是 5/10。
    share：拿全额经验的比例。没上场的「跟队」伙伴传 growth.BENCH_SHARE，向下取整但至少 1 点。"""
    # The extra wild species have no story XP table. Give rarer opponents a larger yield.
    base = SPECIES.get(opponent['key'], (None, 50+5*opponent['rank']))[1]
    amount = scaled_xp(base, opponent['level'], partner['level'])
    if share < 1:
        amount = max(1, int(amount*share))
    return gain(partner, amount, line, cap)


def gain(partner, amount, line, cap=MAX_LEVEL, one_level=True):
    """给一只伙伴加 amount 点经验：不超过上限 cap，按家族门槛进化。打赢（reward）和放生（release.py）共用。
    one_level：打赢时一场最多升一级（多出的经验丢掉）。放生传 False，只受上限约束，
    这样一次放生多只拿到的经验不会少于一只一只放（评审 L1、N2）。"""
    levels = curve(partner['key'])
    xp, level = partner['xp'], partner['level']
    amount = max(0, int(amount))
    top = levels[cap-1] if not one_level or level+1 >= cap else levels[level+1]-1
    new_xp = max(xp, min(xp+amount, top))
    new_level = bisect_right(levels, new_xp)
    gates = requirements(partner['key'])
    stage = min(len(line)-1, sum(n <= new_level for n in gates))
    # A recruited boss may already exceed the usual level gate for its form.
    if partner.get('form') in line:
        stage = max(stage, line.index(partner['form']))
    form = line[stage]
    if partner['key'] == 'eevee':
        if partner['form'] in EEVEE_EVOLUTIONS:
            form = partner['form']
        elif stage:
            roll = partner.get('evolution_roll', 0)
            # 27% 水、27% 雷、26% 火、10% 太阳、10% 月亮。
            form = EEVEE_EVOLUTIONS[bisect_right((27, 54, 80, 90), roll)]
    return dict(partner, xp=new_xp, level=new_level, form=form,
                floor=levels[new_level-1], next=levels[new_level] if new_level<cap else None)


class Encounter:
    """对战只分胜负。不在战斗里投球：赢了以后野生伙伴趴在原地，回到野外再投（见 wild.Field.knock_down）。"""
    def __init__(self, partner, target, lineup):
        self.partner = partner
        self.target = target
        self.game = Match([[unit['family']] for unit in lineup], True, opponents=[],
                          gates=[list(REQUIREMENTS),list(REQUIREMENTS)])
        # Field evolution happens between fights, never via an in-battle card.
        self.game.spec['field'] = lineup
        self.game.meta['count'] = 1.5
        self.retreating = False
        self.outcome = None
        self.delay = 0
        self.loading = 0
        self.host = 0
        self.seats = []
        self.ally_slots = []
        self.ally_used = set()
        self.ally_tonic = None
        self.ai_ally = False

    def join(self, seat, slots, party, ai=False):
        """第二位训练家加入。ai：单人模式的同伴，没有页面要载入，由裁判里的战术 AI 出牌。"""
        self.seats.append(seat)
        self.ai_ally = ai
        self.ally_slots = slots
        self.ally_used = {slots[0]}
        self.game.join_party = party
        self.game.meta['loaded'][1] = ai
        self.game.meta['mounted'][1] = ai
        self.game.assist[1] = ai

    def meta(self, seat):
        meta = self.game.meta.copy()
        if self.host == 1:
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
        # AI 同伴一开场就在，不用等它载入：直接算双人，过场和提示都不会说「等好友」。
        return dict(kind='wildFight', key=self.target['key'], level=self.target['level'],
                    hp=math.ceil(self.health()*100), ending=self.outcome, coop=self.game.joined or self.ai_ally,
                    joining=len(self.seats)>1 and not self.ai_ally and not all(self.game.meta['mounted']))

    def act(self, name, value, seat=0):
        if self.outcome or self.retreating or self.game.winner:
            return
        if name == 'retreat':
            self.retreating = True
        elif name in ('load','mount','card'):
            self.game.action(seat,name,value)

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
