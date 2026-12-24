"""The feed bucket of the ranch speaks by the sheep that really come running (world/ranch_flock.py):
the server's timetable against the one that draws them, and the words on it.
"""
import json
import unittest

import test_map_ranch as ranch
from test_map_ranch import HERE, WEB, node
from world import ranch_flock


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


class Bucket(unittest.TestCase):
    setUp, use, at_hour = ranch.Play.setUp, ranch.Play.use, ranch.Play.at_hour

    def shake(self, hour, seat=0):
        self.f.now += 9
        self.at_hour(hour)
        return self.use('ranch_bucket', seat)

    def test_words_and_sheep_agree_at_dusk_and_in_the_morning(self):
        for hour in (6.6, 7.05, 7.2, 7.3, 7.45, 17.05, 17.3, 17.6):
            with self.subTest(hour=hour):
                n, words = ranch_flock.grazing(hour*60), self.shake(hour)
                self.assertNotIn('都回家了', words)
                self.assertNotIn(words, HERE['ranch_bucket']['turns'])
                if n:
                    self.assertIn(f'{n} 只羊跑了过来', words)
                else:
                    self.assertIn('还没走到', words)
        self.assertIn('接着往家走', self.shake(18.2))
        for hour in (20, 2, 6):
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
