"""One trainer versus one wild individual, using the regular Godot referee."""
from bisect import bisect_right
import math
from secrets import randbelow

from battle import scenery
from battle.bridge import ENDING, Match
from creatures.growth import CURVES, MAX_LEVEL, REQUIREMENTS, SPECIES, scaled_xp, requirements


def curve(key):
    # Extra wild families use the game's standard cubic progression.
    return CURVES[SPECIES[key][0] if key in SPECIES else 'medium-fast']


def member(key, level, area, cap=MAX_LEVEL):
    levels = curve(key)
    mon = dict(key=key, form=key, area=area, level=level, xp=levels[level-1],
               floor=levels[level-1], next=levels[level] if level < cap else None)
    return with_evolution_roll(mon)


EEVEE_EVOLUTIONS = ('vaporeon', 'jolteon', 'flareon', 'espeon', 'umbreon')


def with_evolution_roll(mon):
    # Each Eevee rolls once in advance, so that the growth preview matches the result and loading
    # does not roll again.
    if mon.get('key') == 'eevee' and mon.get('form') == 'eevee' and 'evolution_roll' not in mon:
        return dict(mon, evolution_roll=randbelow(100))
    return mon


def capped(mon, cap):
    """Recompute the experience needed for the next level after the cap changed (a new badge).
    Experience and level stay the same.
    """
    levels = curve(mon.get('key'))
    level = mon.get('level')
    if type(level) is not int or not 1 <= level <= len(levels):
        return mon
    return dict(with_evolution_roll(mon), next=levels[level] if level < min(cap, len(levels))
                else None)


def reward(partner, opponent, line, cap=MAX_LEVEL, share=1):
    """Resolve only the active individual's progress. One level at most per encounter.
    cap: the trainer's current level cap (growth.level_cap). A partner above it, such as a legend
    that joined, gains nothing.
    Evolution levels come from the family (growth.requirements).
    share: part of the full experience; team members that did not fight pass growth.BENCH_SHARE.
    Rounded down, at least 1.
    """
    # The extra wild species have no story XP table. Give rarer opponents a larger yield.
    base = SPECIES.get(opponent['key'], (None, 50+5*opponent['rank']))[1]
    amount = scaled_xp(base, opponent['level'], partner['level'])
    if share < 1:
        amount = max(1, int(amount*share))
    return gain(partner, amount, line, cap)


def gain(partner, amount, line, cap=MAX_LEVEL, one_level=True):
    """Give a partner `amount` experience: never above cap, evolving at the levels of its family.
    Shared by battle wins (reward) and release.py.
    one_level: at most one level per won battle, and the rest is lost. A release passes False and
    is only limited by the cap, so that a batch never pays less than single releases.
    """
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
            # 27% Vaporeon, 27% Jolteon, 26% Flareon, 10% Espeon, 10% Umbreon.
            form = EEVEE_EVOLUTIONS[bisect_right((27, 54, 80, 90), roll)]
    if partner.get('stays') is not None:  # a little one of a story that grows when the story says so
        form = partner['form']
    return dict(partner, xp=new_xp, level=new_level, form=form,
                floor=levels[new_level-1], next=levels[new_level] if new_level < cap else None)


class Encounter:
    """A wild battle only decides who wins. Nothing is thrown during it: the beaten partner lies
    in the field, and the throw happens there (field/encounters.py, knock_down).
    """
    # Side of each entry in seats, and the people behind the other sides (battle/trainers.py).
    sides = ('player', 'a2')
    foes = {}

    def __init__(self, partner, target, lineup):
        self.partner = partner
        self.target = target
        self.game = Match([[unit['family']] for unit in lineup], True, opponents=[],
                          gates=[list(REQUIREMENTS), list(REQUIREMENTS)])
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
        # See battle/comeback.py: chances by (side, party index), and what evolved, by seat.
        self.comebacks = {}
        self.evolved = {}

    def join(self, seat, slots, party, ai=False):
        """The second trainer joins. ai: the solo companion, who has no page to load and is played
        by the referee's tactical AI.
        """
        self.seats.append(seat)
        self.ai_ally = ai
        self.ally_slots = slots
        self.ally_used = {slots[0]}
        self.game.join_party = party
        self.game.meta['loaded'][1] = ai
        self.game.meta['mounted'][1] = ai
        self.game.assist[1] = ai

    def alone_again(self):
        """The joining of the second trainer was taken back (rooms/rewind.py). An engine that has
        their party already plays it by itself.
        """
        game = self.game
        if len(self.seats) > 1 or game.join_party is None:
            return
        game.assist[1] = game.joined or game.lock
        game.meta['loaded'][1] = game.meta['mounted'][1] = True
        game.join_party = None

    def meta(self, seat):
        meta = self.game.meta.copy()
        if self.host == 1:
            for key in ('loaded', 'mounted'):
                meta[key] = meta[key][::-1]
        return meta

    def health(self):
        frame = self.game.frame(0)
        if not frame:
            return 1
        unit = frame['state']['units']['opponent_0']
        return max(0, min(1, unit['hp']/max(unit['max_hp'], 1)))

    def scene(self):
        # The AI companion is there from the start and has nothing to load, so it is a two-trainer
        # battle at once and no text says "waiting for your friend".
        return dict(kind='wildFight', **scenery.opening(self.game.look), key=self.target['key'], level=self.target['level'],
                    hp=math.ceil(self.health()*100), ending=self.outcome,
                    coop=self.game.joined or self.ai_ally,
                    joining=len(self.seats) > 1 and not self.ai_ally
                    and not all(self.game.meta['mounted']))

    def act(self, name, value, seat=0):
        if self.outcome or self.retreating or self.game.winner:
            return
        if name == 'retreat':
            self.retreating = True
            self.game.abandon()
        elif name in ('load', 'mount', 'card', 'next', 'pass'):
            self.game.action(seat, name, value)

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
            self.outcome = {'A': 'victory', 'B': 'loss',
                            'draw': 'draw'}.get(self.game.winner, 'error')
            self.delay = 0 if self.outcome == 'error' else ENDING if self.game.knocked_out else .45
        return None
