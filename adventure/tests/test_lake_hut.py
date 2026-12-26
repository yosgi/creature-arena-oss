"""Auntie Sedge at home in the reed hut (stories/lake_hut.py)."""
import unittest
from math import dist

from activities.life import HOUR
from rooms.session import Adventure
from stories.lake_folk import SEDGE
from stories.lake_hut import HUT, LOOM
from world.regions import Z, center

LAKE = Z('starfall_lake')


def world(hour, region=HUT):
    game = Adventure()
    game.open_picker()
    game.choose(0, [0])
    game.choose(1, [1])
    f = game.field
    f.life.offset = hour*HOUR-f.now
    for i, p in enumerate(f.players):
        f.act(i, 'dismiss', None)
        p.update(region=region, pos=center(6, 6) if region == HUT else center(32, 24))
    f.sky = '晴'
    f.lake_folk.clear()
    return f


def run(f, seconds, dt=.1):
    walked = []
    for _ in range(round(seconds/dt)):
        f.now += dt
        f.tick_lake_folk(dt)
        f.tick_lake_hut(dt)
        walked.append((f.lake_hut is not None, f.lake_hut_at()[0]))
    return walked


class Hut(unittest.TestCase):
    def test_she_is_in_her_hut_at_night_only(self):
        for hour, there in ((22, True), (2, True), (10, False), (18, False)):
            with self.subTest(hour):
                f = world(hour, LAKE)
                run(f, .5)
                self.assertEqual(there, f.lake_hut is not None)

    def test_she_is_never_seen_outside_and_inside_at_once(self):
        f = world(20.9)
        for _ in range(900):
            run(f, .2)
            if f.lake_hut is not None and f.lake_hut > 60:
                self.assertEqual('home', f.lake_folk_of(SEDGE)['doing'])
        self.assertIsNotNone(f.lake_hut)

    def test_she_walks_out_when_somebody_is_there_at_five(self):
        f = world(4, LAKE)
        run(f, .2)
        f.players[0].update(region=HUT, pos=center(6, 6))
        run(f, .2)
        self.assertEqual(list(center(*LOOM)), f.lake_hut_at()[0])
        f.life.offset = 5.05*HOUR-f.now
        walked = run(f, 6)
        self.assertFalse(walked[-1][0])
        steps = [dist(a[1], b[1]) for a, b in zip(walked, walked[1:]) if b[0]]
        self.assertGreater(len(steps), 10)
        self.assertLess(max(steps), 6)

    def test_first_words_come_once_and_the_rest_take_turns(self):
        f = world(22)
        run(f, .2)
        first = f.lake_hut_rows(0, True)
        self.assertEqual(3, len(first))
        self.assertIn('lake_met:hut', f.flags)
        f.sky = '晴'
        self.assertEqual(3, len({f.lake_hut_rows(0, False) for _ in range(3)}))
        f.sky = '小雨'
        self.assertEqual(4, len({f.lake_hut_rows(0, False) for _ in range(4)}))


if __name__ == '__main__':
    unittest.main()
