"""Starfall Lake: whatever one can press answers, at every hour, in every weather and at every step of the
story. Before a merge run it with PRESSES=full."""
import unittest

from presses import press_all
from rooms.session import Adventure
from stories.lake_data import LAKE
from stories.lake_folk import DAYS
from stories.lake_stage import AFTER, ASKED, CAME, FIRST, HEARD, KNOT, NET, SEEN, SWUM

PLANS = (4, 7, 12, 18, 20, 22)  # one hour of every plan of the day
MET = {SEEN: '1', FIRST: '1', **dict.fromkeys(AFTER, '1'), HEARD: '1'}
STATES = {
    'net': {**MET, CAME: 'out'},
    'knots': {**MET, CAME: 'gone'},
    'free': {**MET, CAME: 'gone', KNOT[0]: '1', KNOT[1]: '1', NET: '1', 'spring': '1', 'lake_freed': '1',
             SWUM: '1', ASKED: '1'},
}


def game(solo=False):
    g = Adventure()
    g.solo = solo
    g.open_picker()
    g.choose(0, [0])
    if not solo:
        g.choose(1, [1])
    f = g.field
    for i in (0, 1):
        f.act(i, 'dismiss', None)
    f.tide_story['active'] = True
    f.flags['ranch_fraud'] = 'done'
    return f


class EveryPress(unittest.TestCase):
    def press(self, state, talkers=tuple(DAYS), **how):
        def make(solo):
            f = game(solo)
            f.flags.update(STATES[state])
            return f
        opened = press_all(self, make, (LAKE,), tour=PLANS, **how)
        for who in talkers:
            self.assertTrue(opened[who], f'{who} never spoke')

    def test_while_she_is_in_the_net(self):
        self.press('net')

    def test_with_the_knots_still_tied(self):
        self.press('knots')

    def test_when_the_lake_is_clear(self):
        self.press('free')

    def test_people_on_their_ways(self):
        self.press('free', watching=True)


if __name__ == '__main__':
    unittest.main()
