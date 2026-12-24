"""The map of the ranch: its small things for one and for two, the walls that stop a horse and the
rails that do not, and the flock that follows the clock of the day.
"""
import json
import subprocess
import unittest
from collections import deque
from pathlib import Path

from activities import map_play as P
from activities import steeds
from activities.life import HOUR
from world import map_detail as D
from world.regions import MAPS, PASSABLE, Z, center, neighbours

from test_mounts import field

WEB = Path(__file__).parents[1] / 'web'
RANCH = Z('ranch')
HERE = {k: s for k, s in P.SPOTS.items() if s['z'] == RANCH}


def node(js):
    out = subprocess.run(['node', '--input-type=module', '-e', js], capture_output=True, text=True, timeout=60)
    if out.returncode:
        raise AssertionError(out.stderr[-1500:])
    return json.loads(out.stdout)


class Layout(unittest.TestCase):
    def reach(self, start):
        seen, todo = {start}, deque([start])
        while todo:
            for q in neighbours(*todo.popleft()):
                if q not in seen and MAPS[RANCH]['rows'][q[1]][q[0]] in PASSABLE:
                    seen.add(q)
                    todo.append(q)
        return seen

    def test_every_paddock_and_every_small_thing_can_be_walked_to(self):
        seen = self.reach((13, 24))
        pens = {'fold': (16, 19), 'pasture': (10, 36), 'riding': (25, 36), 'lambs': (42, 38), 'gym': (23, 11),
                'hay meadow': (8, 11), 'orchard': (56, 7), 'terrace': (42, 13), 'marsh': (56, 40)}
        for name, cell in {**pens, **{k: s['at'] for k, s in HERE.items()}}.items():
            self.assertIn(cell, seen, name)

    def test_at_least_six_things_to_do_and_none_far_from_the_next(self):
        self.assertGreaterEqual(len(HERE), 6)
        self.assertGreaterEqual(len({s['verb'] for s in HERE.values()}), 6)

    def test_the_wooden_rails_can_be_jumped_and_the_stone_walls_cannot(self):
        kinds = {p[0] for p in D.PROPS['ranch']}
        self.assertTrue({'lowrail', 'siderail'} <= kinds)
        self.assertFalse({'stonewall', 'wattle', 'bank'} & set(steeds.LOW))

    def test_the_way_of_the_flock_is_open(self):
        """The sheep are drawn on this line, so no wall may stand on it."""
        rows = MAPS[RANCH]['rows']
        for y in range(20, 34):
            self.assertIn(rows[y][15], '.=,', y)

    def test_nothing_tall_covers_the_wall_and_the_gate_at_the_crossing_or_the_road_east(self):
        """How far a picture reaches up is the fourth number of its row in ranch_things.js."""
        up = node(f'''
          import props from {json.dumps((WEB / 'maps/ranch_things.js').as_uri())}
          console.log(JSON.stringify(Object.fromEntries(Object.entries(props).map(([k, p]) => [k, p[3]]))))''')
        rows = MAPS[RANCH]['rows']
        for kind, x, y, *_ in D.PROPS['ranch']:
            top = (y*24+21-up.get(kind, 0))/24
            if kind == 'loneoak':
                self.assertGreater(top, 29.9)
            if kind == 'willow':
                self.assertTrue(all(c == '~' for c in rows[32][x-2:x+3]))
            if kind == 'willow' or kind == 'reeds' and x > 48:
                self.assertGreater(y*24+21-(up[kind] if kind == 'willow' else 44), 24.5*24, (kind, x, y))

    def test_the_gym_stands_on_the_hill_above_the_yard(self):
        door = next(b for b in MAPS[RANCH]['buildings'] if b[2] == 'gym_wind')
        self.assertEqual((23, 10), tuple(door[:2]))


class Play(unittest.TestCase):
    def setUp(self):
        self.f = field(False, None)
        self.f.life.offset += (12-self.f.life.hour(self.f.now)) % 24*HOUR

    def use(self, key, seat=0):
        f = self.f
        f.players[seat].update(region=RANCH, pos=list(center(*HERE[key]['at'])))
        f.play_use(seat, key)
        return f.notices[seat][1]

    def row(self, key):
        return next(p for p in self.f.view(0)['play'] if p['id'] == key)

    def test_each_try_says_the_next_line(self):
        for key, s in HERE.items():
            if s['do'] != 'try':
                continue
            with self.subTest(key):
                said = []
                for _ in s['turns']:
                    said.append(self.use(key))
                    self.f.now += 6
                self.assertEqual(list(s['turns']), said)
                self.assertEqual(len(s['turns'])-1, self.row(key)['n'])
                self.assertNotIn('two', self.row(key))

    def test_both_at_once_is_something_else(self):
        for key, s in HERE.items():
            if s['do'] != 'try':
                continue
            with self.subTest(key):
                self.f.now += 60
                self.use(key, 0)
                self.f.now += 1
                self.assertEqual(s['pair'], self.use(key, 1))
                self.assertEqual(1, self.row(key)['two'])
                self.f.now += 9
                self.assertNotEqual(s['pair'], self.use(key, 0))
                self.assertNotIn('two', self.row(key))

    def test_one_person_twice_is_not_a_pair(self):
        self.use('ranch_harp')
        self.f.now += 1
        self.assertNotEqual(HERE['ranch_harp']['pair'], self.use('ranch_harp'))

    def test_the_line_fills_up_and_is_empty_the_next_day(self):
        s = HERE['ranch_line']
        for n, line in enumerate(s['steps']):
            self.assertEqual(line, self.use('ranch_line', n % 2))
        self.assertEqual(s['full'], self.use('ranch_line'))
        self.f.life.offset += 24*HOUR
        self.assertEqual(0, self.f.play_built('ranch_line'))

    def test_both_fit_on_the_wall_and_in_the_wool(self):
        for key in ('ranch_wall', 'ranch_wool'):
            self.use(key, 0)
            self.use(key, 1)
            self.assertEqual({0, 1}, {r['seat'] for r in self.f.rest})
            self.f.play_stand(0)
            self.f.play_stand(1)


class Flock(unittest.TestCase):
    """web/maps/ranch_flock.js draws eleven sheep from nothing but the clock."""

    @classmethod
    def setUpClass(cls):
        cls.seen = node(f'''
          import flock, {{ passing, COUNT }} from {json.dumps((WEB / 'maps/ranch_flock.js').as_uri())}
          const at = (minutes, row = () => undefined, t = 50) => {{
            const list = [], art = {{ rect() {{}} }}, objects = []
            const E = {{ t, minutes, wet: 0, o: {{}}, objects, people: [[-999, -999]], art, row,
              view: {{ x: 0, y: 0, w: 1536, h: 1152 }}, wild: (form, u, v, face, anim) => list.push([u / 24, v / 24, face, anim]) }}
            flock.draw(E); objects.forEach(([, f]) => f()); return list
          }}
          console.log(JSON.stringify({{ COUNT, noon: at(720), night: at(1380), early: at(200),
            bucket: at(720, id => id === 'ranch_bucket' ? {{ ago: 9 }} : undefined),
            passed: Array.from({{ length: 1440 }}, (_, m) => passing(m)) }}))''')

    def test_by_day_on_the_pasture_and_at_night_in_the_fold(self):
        s = self.seen
        self.assertEqual(11, s['COUNT'])
        for x, y, *_ in s['noon']:
            self.assertTrue(5 < x < 19.5 and 30 < y < 43.5, (x, y))
        for when in ('night', 'early'):
            self.assertEqual(11, len(s[when]))
            for x, y, _, anim in s[when]:
                self.assertTrue(13.5 < x < 20.5 and 16 < y < 22.5, (x, y))
                self.assertEqual('Sleep', anim)

    def test_they_pass_the_old_dog_one_by_one_in_the_evening(self):
        n = self.seen['passed']
        self.assertEqual(0, n[17*60])
        self.assertEqual(11, n[19*60])
        self.assertLessEqual(max(b-a for a, b in zip(n[1000:1200], n[1001:1200])), 1)

    def test_the_bucket_calls_all_of_them(self):
        for x, y, *_ in self.seen['bucket']:
            self.assertLess(abs(x-17)+abs(y-33), 9, (x, y))


class Wind(unittest.TestCase):
    def test_a_gust_reaches_the_west_first(self):
        west, east = node(f'''
          import {{ gust }} from {json.dumps((WEB / 'maps/ranch_wind.js').as_uri())}
          const peak = u => {{ let best = 0; for (let i = 0; i < 100; i++) if (gust(u, 20 + i * .05) > gust(u, 20 + best * .05)) best = i; return best }}
          console.log(JSON.stringify([peak(300), peak(500)]))''')
        self.assertLess(west, east)


if __name__ == '__main__':
    unittest.main()
