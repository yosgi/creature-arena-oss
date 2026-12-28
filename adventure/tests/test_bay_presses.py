"""Shipwreck Bay, the hold of the wreck and the five huts: whatever one can press answers, at every hour
and in every weather, at each stage of the story."""
import unittest

from presses import press_all
from rooms.session import Adventure
from stories.bay_data import (AUNT, BAY, BOX, BRIGADE, BUILT, BYE, DAY, DOUSED, ELDER, GYARADOS, HOLD, MAN, MET, PHOTO, RAIN, SENT,
                              SITES, TALK)
from stories.bay_folk import KEYS
from stories.homes_data import BAY_ROOMS
from world.regions import center

FREED = (MET, TALK, *SITES)
CALM = (*FREED, GYARADOS, RAIN, BYE, SENT)
# Flags of the stage, and the days since the rain (None before it).
STAGES = {
    'burning': ((MET, TALK), None),
    'brigade': ((MET, TALK, DOUSED, BRIGADE), None),
    'freed': (FREED, None),
    'day after': (CALM, 1),
    'mended': ((*CALM, PHOTO), 6),
}
PLANS = (4, 9, 13, 18, 22)  # one hour of every part of the day
VILLAGERS = (AUNT, MAN, ELDER)


def field(stage, solo=False):
    g = Adventure()
    g.players[0]['name'], g.players[1]['name'] = '甲', '乙'
    g.solo = solo
    g.open_picker()
    for i in range(1 if solo else 2):
        g.choose(i, [i])
    f = g.field
    f.panel, f.words = [None, None], [[], []]
    flags, days = STAGES[stage]
    f.flags.update(dict.fromkeys(flags, 'x'))
    if days is not None:
        f.flags[DAY] = str(f.life.day(f.now)-days)
        f.flags[BUILT] = str(min(days, 5))
    f.bay_houses = None
    for i in (0, 1):
        f.players[i].update(region=BAY, pos=center(39+i, 29))
    f.grace = [f.now+1e6]*2
    f.tick(.05)
    return f


class EveryPress(unittest.TestCase):
    def press(self, stage, zones, talkers, **how):
        opened = press_all(self, lambda solo: field(stage, solo), zones, **how)
        for who in talkers:
            self.assertTrue(opened[who], f'{who} never spoke')

    def test_while_it_burns(self):
        self.press('burning', (BAY,), (*VILLAGERS, *KEYS))

    def test_with_the_fire_brigade(self):
        self.press('brigade', (BAY,), KEYS, tour=PLANS)

    def test_when_all_are_freed(self):
        self.press('freed', (BAY,), KEYS, tour=PLANS)

    def test_the_day_after(self):
        self.press('day after', (BAY, HOLD), (*VILLAGERS, *KEYS, BOX), tour=PLANS)

    def test_the_mended_village(self):
        self.press('mended', (BAY, HOLD, *BAY_ROOMS), VILLAGERS, tour=PLANS)
