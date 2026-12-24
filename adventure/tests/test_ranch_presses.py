"""The ranch, its cottage, wool shed, kennel, dairy, herb house and Wind gym: whatever one can press
answers, at every hour, in every weather and wherever the stories are (presses.py)."""
import unittest
from unittest.mock import patch

from activities.life import HOUR
from field import population, spacing
from presses import press_all
from rooms.session import Adventure
from stories.ranch import CALL, CHOICE, EVIDENCE, FRAUD, HUT, LEAD, LOST, PAID, RANCH, SHEEP
from stories.ranch_life import (BLANKET, BOARD, CARRY, COUNTED, DAIRY, DAIRYMAID, DOG, EWE, HEARD, KENNEL, KITE,
                                KITE_KID, LETTER, REPLY, ROPE, RUN, SHEPHERD, WEAVER, WOOL)
from stories.ranch_blanket import SHED
from world.regions import Z, center

HERBS, GYM = Z('room.herbalist'), Z('room.wind_gym')
ROOMS = (HUT, HERBS, GYM, SHED, KENNEL, DAIRY)
CAUGHT = {CHOICE: '0', PAID: '30', EVIDENCE: 'x', LEAD: '0', FRAUD: 'x'}
# How far the stories are: Axiang's trick on the left of the comma, the everyday ones on the right.
STATES = {
    'new': {},
    'paid': {CHOICE: '0', PAID: '30', WOOL[0]: '1'},
    'refused': {CHOICE: 'refused', HEARD: '1', **{key: '1' for key in WOOL}},
    'proof': {CHOICE: 'both', PAID: '15,15', EVIDENCE: 'x', LEAD: '1', ROPE: '1', KITE: '1'},
    'lost': {CHOICE: 'refused', EVIDENCE: 'x', LEAD: '0', LOST: 'lost'},
    'carrying': {**CAUGHT, **{key: '1' for key in WOOL}, CARRY: 'ewe:1', ROPE: '1', KITE: '1', LETTER: 'pony:0'},
    'done': {**CAUGHT, BLANKET: 'lamb', HEARD: '1', ROPE: '1', RUN: '1', COUNTED: 'day:0', KITE: '1',
             LETTER: 'pony:0', REPLY: '1'},
}
LAID = {}


def spread_once(z, n, rng):
    """The places of the wild partners: only those of the ranch differ from game to game here. To lay
    out all the other maps again takes nearly all the time."""
    if z == RANCH:
        return spacing.spread(z, n, rng)
    if (z, n) not in LAID:
        LAID[z, n] = spacing.spread(z, n, rng)
    return [list(at) for at in LAID[z, n]]


def game(solo, flags, called=True):
    g = Adventure()
    g.players[0]['name'], g.players[1]['name'] = '甲', '乙'
    g.solo = solo
    g.open_picker()
    with patch.object(population, 'spread', spread_once):
        for i in range(1 if solo else 2):
            g.choose(i, [i])
    f = g.field
    f.panel = [None, None]
    f.life.offset += (9-f.life.hour(f.now)) % 24*HOUR
    f.flags.update(flags)
    for i in (0, 1):
        f.players[i].update(region=RANCH, pos=center(23, 26+i))
        if called:
            f.seen[i][CALL] = 1
    f.grace = [f.now+1e6]*2  # no wild partner interferes
    f.tick(.05)
    return f


class EveryPress(unittest.TestCase):
    """All 24 hours in the first state, one hour of every part of the day in the others. Before a merge
    run it with PRESSES=full."""

    def press(self, state, talkers, zones=(RANCH, *ROOMS), tour=(5, 8, 12, 17, 19, 22), **how):
        opened = press_all(self, lambda solo: game(solo, STATES[state]), zones, tour=tour, **how)
        for who in talkers:
            self.assertTrue(opened[who], f'{who} never spoke in {dict(opened)}')

    def test_on_the_first_day(self):
        self.press('new', (FRAUD, WEAVER, SHEPHERD, DOG, EWE, BOARD, KITE, *WOOL), tour=range(24))

    def test_after_paying(self):
        self.press('paid', (FRAUD, SHEEP))

    def test_after_refusing_with_all_the_wool(self):
        self.press('refused', (FRAUD, WEAVER))

    def test_with_the_proof(self):
        self.press('proof', (FRAUD, DOG, KITE_KID))

    def test_after_a_lost_battle(self):
        self.press('lost', (FRAUD,))

    def test_with_the_blanket_on_the_way(self):
        self.press('carrying', (SHEEP, DAIRYMAID))  # at the ewe there is no page, but the blanket

    def test_when_everything_is_told(self):
        self.press('done', (SHEEP, SHEPHERD, DAIRYMAID, KITE_KID))

    def test_people_on_their_ways(self):
        self.press('done', (), (RANCH,), watching=True)


if __name__ == '__main__':
    unittest.main()
