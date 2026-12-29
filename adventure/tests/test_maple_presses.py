"""Maple Town: whatever one can press answers, at every hour, in every weather and at every step of the story.
Before a merge run it with PRESSES=full."""
import unittest

from presses import press_all
from rooms.session import Adventure
from stories import maple_story as ms, maple_town as mt

PLANS = (4, 8, 12, 17, 20, 23)  # one hour of every plan of the day
READ = {'before': (), 'searching': (ms.LOST,), 'after': (ms.LOST, ms.HINT, ms.RAILS)}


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
    f.flags[ms.HIS_PHOTO] = '1'
    return f


class EveryPress(unittest.TestCase):
    def press(self, state, zones=(mt.TOWN, mt.STATION, mt.INN, mt.BAKERY), **how):
        def make(solo):
            f = game(solo)
            for i in (0, 1):
                for key in READ[state]:
                    f.note_read(i, key)
                if state == 'after':
                    f.seen[i]['maple'] = '胜利'
                    f.town_set('maple_tour', i)
            return f
        return press_all(self, make, zones, tour=PLANS, **how)

    def test_on_the_first_day(self):
        self.assertTrue(self.press('before')[ms.MASTER])

    def test_once_the_trail_is_lost(self):
        self.press('searching')

    def test_when_the_town_is_done(self):
        self.press('after')

    def test_in_the_tower(self):
        self.press('after', tuple(mt.FLOORS))


if __name__ == '__main__':
    unittest.main()
