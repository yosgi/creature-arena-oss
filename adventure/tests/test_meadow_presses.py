"""Windmill Meadow and its mill: whatever one can press answers, at every hour and in every weather,
the boy who sleeps in the mill too."""
import unittest

from presses import press_all
from stories.meadow_data import MEADOW, MILL
from stories.meadow_folk import BED, DUO, MAILI, MAILI_BED, PU
from test_meadow_story import clock, game, run
from world.regions import center

LATER = dict(mead_flour='-5', mead_told='1')
STATES = {
    'asleep': {},
    'fight': dict(road='1', road_method='fight'),
    'bread': dict(road='1', road_method='bread', **LATER),
    'flute': dict(road='1', road_method='flute', **LATER),
    'lullaby': dict(road='1', road_method='lullaby', **LATER),
}
PLANS = (4, 8, 12, 15, 19, 22)  # one hour of every plan of the day; asleep in the lane all 24 are tried
NIGHT = (21, 22, 2, 5)


def at_night(hour=22, solo=False, at=((9, 7), (6, 8))):
    """Both in the mill, with Maili in his bed."""
    f = game(solo)
    clock(f, hour)
    for i, spot in enumerate(at):
        f.players[i].update(region=MILL, pos=center(*spot))
    f.tick(.1)
    return f


class EveryPress(unittest.TestCase):
    def press(self, way, **how):
        f = game()
        f.flags.update(STATES[way], meadow_met='1')
        opened = press_all(self, f, (MEADOW, MILL), **how)
        for who in ('road', PU, DUO, MAILI, MAILI_BED):
            self.assertTrue(opened[who], f'{who} never spoke')

    def test_while_it_sleeps_in_the_lane(self):
        self.press('asleep')

    def test_after_the_fight(self):
        self.press('fight', hours=PLANS)

    def test_after_the_bread(self):
        self.press('bread', hours=PLANS)

    def test_after_the_flute(self):
        self.press('flute', hours=PLANS)

    def test_after_the_lullaby(self):
        self.press('lullaby', hours=PLANS)

    def test_people_on_their_ways(self):
        self.press('asleep', watching=True, skies=('晴',))


class Bed(unittest.TestCase):
    def test_the_sleeping_boy_talks_and_offers_nothing(self):
        for solo in (False, True):
            for hour in NIGHT:
                for i in (0,) if solo else (0, 1):
                    with self.subTest(solo=solo, hour=hour, seat=i):
                        f = at_night(hour, solo)
                        f.act(i, 'site', MAILI_BED)
                        self.assertTrue(run(f, 4, lambda: f.panel[i]))
                        panel = f.view(i)['trip']['point']
                        self.assertIn(BED[0], str(panel))
                        self.assertEqual([], panel['buttons'])
                        f.view(1-i)


if __name__ == '__main__':
    unittest.main()
