"""Windmill Meadow and its mill: whatever one can press answers, at every hour and in every weather;
and the bed of the boy in the mill, which nobody walks over while he sleeps."""
import unittest

from presses import press_all
from stories.meadow_data import MEADOW, MILL
from stories.meadow_folk import BED, BED_CELL, DUO, MAILI, MAILI_BED, PU
from test_meadow_story import clock, game, run
from world.regions import cell, center, clear

LATER = dict(mead_flour='-5')
STATES = {
    'asleep': {},
    'fight': dict(road='1', road_method='fight'),
    'bread': dict(road='1', road_method='bread', **LATER),
    'flute': dict(road='1', road_method='flute', **LATER),
    'lullaby': dict(road='1', road_method='lullaby', **LATER),
}
PLANS = (4, 8, 12, 15, 19, 22)  # one hour of every plan of the day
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
    """A tour of all 24 hours while Snorlax lies in the lane, and of one hour of every plan later on.
    Before a merge run it with PRESSES=full."""

    def press(self, way, talkers=('road', PU, DUO, MAILI, MAILI_BED), **how):
        def make(solo):
            f = game(solo)
            f.flags.update(STATES[way], meadow_met='1')
            return f
        opened = press_all(self, make, (MEADOW, MILL), **how)
        for who in talkers:
            self.assertTrue(opened[who], f'{who} never spoke')

    def test_while_it_sleeps_in_the_lane(self):
        self.press('asleep')

    def test_after_the_fight(self):
        self.press('fight', tour=PLANS)

    def test_after_the_bread(self):
        self.press('bread', tour=PLANS)

    def test_after_the_flute(self):
        self.press('flute', tour=PLANS)

    def test_after_the_lullaby(self):
        self.press('lullaby', tour=PLANS)

    def test_people_on_their_ways(self):
        self.press('asleep', (PU, DUO, MAILI), watching=True, tour=PLANS)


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
                        self.assertIn(BED[MAILI_BED][0], str(panel))
                        self.assertEqual([], panel['buttons'])
                        f.view(1-i)

    def test_nobody_walks_over_him_but_everybody_gets_to_him(self):
        f = at_night()
        self.assertIn(BED_CELL, f.walls(0, MILL))
        for x in range(3, 11):
            for y in range(4, 10):
                if (x, y) in f.walls(0, MILL) or not clear(center(x, y), MILL):
                    continue
                with self.subTest(start=(x, y)):
                    f.stop(0)
                    f.panel[0] = None
                    f.players[0]['pos'] = center(x, y)
                    f.act(0, 'site', MAILI_BED)
                    for _ in range(60):
                        f.tick(.1)
                        self.assertNotEqual(BED_CELL, cell(f.players[0]['pos']))
                        if f.panel[0]:
                            break
                    self.assertEqual(MAILI_BED, f.panel[0] and f.panel[0][0])

    def test_by_day_the_bed_is_floor(self):
        f = at_night(12)
        self.assertNotIn(BED_CELL, f.walls(0, MILL))

    def test_who_stands_there_when_he_lies_down_gets_off_and_can_leave(self):
        for solo in (False, True):
            with self.subTest(solo=solo):
                f = at_night(20.9, solo, at=(BED_CELL, BED_CELL))
                self.assertEqual(BED_CELL, cell(f.players[0]['pos']))
                self.assertTrue(run(f, 60, lambda: BED_CELL in f.walls(0, MILL)))
                run(f, .1)
                for i in (0, 1):
                    at = f.players[i]['pos']
                    self.assertNotEqual(BED_CELL, cell(at))
                    self.assertTrue(clear(at, MILL, f.walls(i, MILL)))
                    self.assertLess(abs(at[0]-center(*BED_CELL)[0])+abs(at[1]-center(*BED_CELL)[1]), 40)
                f.act(0, 'interact', 0)  # out through the door
                self.assertTrue(run(f, 8, lambda: f.players[0]['region'] == MEADOW))

    def test_an_errand_over_the_bed_leads_around_it(self):
        # Cell by cell, and straight across it in one line.
        for start, path, end in (((9, 7), [(9, 5), (9, 6)], (9, 5)), ((8, 5), [(10, 7)], (10, 7)),
                                 ((9, 7), [(9, 6)], (9, 7))):
            with self.subTest(start=start, path=path):
                f = at_night(12)
                f.players[0]['pos'] = center(*start)
                f.paths[0] = [center(*at) for at in path]
                clock(f, 22)
                for _ in range(40):
                    f.tick(.1)
                    self.assertNotEqual(BED_CELL, cell(f.players[0]['pos']))
                self.assertEqual(end, cell(f.players[0]['pos']))
                self.assertFalse(f.players[0]['moving'])


if __name__ == '__main__':
    unittest.main()
