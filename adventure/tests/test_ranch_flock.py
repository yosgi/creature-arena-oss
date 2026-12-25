"""The feed bucket of the ranch speaks by the sheep that really come running (world/ranch_flock.py):
the server's timetable against the one that draws them, and the words on it.
"""
import json
import unittest

import test_map_ranch as ranch
from test_map_ranch import HERE, WEB, node
from world import ranch_flock
from world.day import HOUR


class Timetable(unittest.TestCase):
    def test_the_browser_draws_the_same_number_every_minute(self):
        drawn = node(f'''
          import flock from {json.dumps((WEB / 'maps/ranch_flock.js').as_uri())}
          const at = (minutes, ago) => {{
            const list = [], objects = []
            flock.draw({{ t: 50, minutes, wet: 0, o: {{}}, objects, people: [[-999, -999]], art: {{ rect() {{}} }},
              row: id => id === 'ranch_bucket' && ago !== undefined ? {{ ago }} : undefined,
              view: {{ x: 0, y: 0, w: 1536, h: 1152 }}, wild: (form, u, v) => list.push(u + ',' + v) }})
            objects.forEach(([, f]) => f()); return list
          }}
          console.log(JSON.stringify(Array.from({{ length: 1440 }}, (_, m) => {{
            const calm = at(m), called = at(m, 9); return calm.filter((p, i) => p !== called[i]).length }})))''')
        self.assertEqual(drawn, [ranch_flock.grazing(m) for m in range(1440)])


class Pace(unittest.TestCase):
    """Watched in real seconds, as somebody at the screen sees it, whatever an hour of the game lasts."""
    @classmethod
    def setUpClass(cls):
        cls.hour, cls.home, cls.out, cls.nods = node(f'''
          import flock, {{ passing, sheepTime }} from {json.dumps((WEB / 'maps/ranch_flock.js').as_uri())}
          import {{ HOUR }} from {json.dumps((WEB / 'world/day.js').as_uri())}
          const film = (from, seconds, count) => {{
            const o = {{}}, was = [], steps = [], nods = []
            let lag = 0, before = -1
            for (let n = 0; n < seconds * 60; n++) {{
              const t = 100 + n / 60, real = from + n / 60 * 60 / HOUR
              if (n % 6 === 0) lag = [0, .03, .08, .02][n / 6 % 4] // the snapshots arrive a little unevenly
              const minutes = Math.floor(real - lag * 60 / HOUR), list = [], objects = []
              flock.draw({{ t, minutes, wet: 0, o, objects, people: [[-999, -999]], art: {{ rect() {{}} }}, row: () => undefined,
                view: {{ x: 0, y: 0, w: 1536, h: 1152 }}, wild: (form, u, v, face, anim, size) => list.push([size, u, v, anim]) }})
              objects.forEach(([, f]) => f())
              for (const [i, u, v, anim] of list) {{
                const q = was[i]
                // On the straight road between the paddock and the crossing.
                if (q && v > 23 * 24 && v < 29 * 24 && q[1] > 23 * 24 && q[1] < 29 * 24 && n > 120) steps.push([Math.hypot(u - q[0], v - q[1]) * 60, +(anim === 'Walk')])
                was[i] = [u, v]
              }}
              if (count) {{
                const now = passing(sheepTime(minutes)), by = list.filter(q => q[2] <= 25 * 24 + 21).length
                if (now !== by) nods.push([n, now, by])
                before = now
              }}
            }}
            return [steps, nods]
          }}
          const [home, nods] = film(1018, 60, true), [out] = film(388, 45)
          const sum = a => [Math.min(...a.map(q => q[0])), Math.max(...a.map(q => q[0])), a.length, a.every(q => q[1])]
          console.log(JSON.stringify([HOUR, sum(home), sum(out), nods.length]))''')

    def test_the_page_and_the_server_have_the_same_hour(self):
        self.assertEqual(HOUR, self.hour)

    def test_they_walk_evenly_at_the_speed_their_feet_go(self):
        for low, high, many, walk in (self.home, self.out):
            self.assertGreater(many, 1000)
            self.assertTrue(walk)
            self.assertGreater(low, 37)
            self.assertLess(high, 44)

    def test_the_old_dog_nods_at_the_sheep_that_is_passing(self):
        self.assertLessEqual(self.nods, 11)  # a frame at most for each

    def test_one_after_the_other_and_none_far_behind(self):
        # seconds between two at the crossing
        passed = sorted((a+ranch_flock._to_dog(way)/ranch_flock.PACE)*HOUR/60 for a, way in zip(ranch_flock.LEAVES, ranch_flock.WAYS))
        for a, b in zip(passed, passed[1:]):
            self.assertAlmostEqual(4, b-a)


class Bucket(unittest.TestCase):
    setUp, use, at_hour = ranch.Play.setUp, ranch.Play.use, ranch.Play.at_hour

    def shake(self, hour, seat=0):
        self.f.now += 9
        self.at_hour(hour)
        return self.use('ranch_bucket', seat)

    def test_words_and_sheep_agree_at_dusk_and_in_the_morning(self):
        for hour in (6.55, 6.7, 6.75, 6.8, 6.92, 17.05, 17.3, 17.5):
            with self.subTest(hour=hour):
                n, words = ranch_flock.grazing(hour*60), self.shake(hour)
                self.assertNotIn('都回家了', words)
                self.assertNotIn(words, HERE['ranch_bucket']['turns'])
                if n:
                    self.assertIn(f'{n} 只羊跑了过来', words)
                else:
                    self.assertIn('还没走到', words)
        self.assertIn('接着往家走', self.shake(17.76))
        for hour in (18, 20, 2, 6):
            self.assertIn(self.shake(hour), HERE['ranch_bucket']['words'](hour*60))
            self.assertIn('都回家了', HERE['ranch_bucket']['words'](hour*60)[0])
        for hour in (9, 16.9):
            self.assertIn(self.shake(hour), HERE['ranch_bucket']['turns'])


class Line(unittest.TestCase):
    setUp, use = ranch.Play.setUp, ranch.Play.use

    def test_nothing_dries_in_the_rain(self):
        for _ in HERE['ranch_line']['steps']:
            self.use('ranch_line')
        self.f.sky = '晴'
        self.assertIn('干了', self.use('ranch_line'))
        self.f.sky = '小雨'
        self.assertIn('滴水', self.use('ranch_line'))
        self.assertNotIn('干了', self.use('ranch_line'))


if __name__ == '__main__':
    unittest.main()
