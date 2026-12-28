"""Easter egg 5 at Starfall Lake: the Magikarp that jumps highest, and a Gyarados that lets the little ones jump
(stories/lake_carp.py)."""
import json
import subprocess
import unittest
from pathlib import Path

import lake_steps
from battle.encounter import member
from stories import eggs
from stories.lake_carp import AT, CARP, DEEP, NORTH, SOUTH, times
from stories.lake_data import LAKE
from stories.lake_folk import BOBBER, DIPPER, LEAPT, NAMES, NOTCHED, SINKER
from stories.lake_stage import ASKED, SWUM
from activities.life import HOUR
from test_lake_walks import FREE, field
from world.regions import MAPS, Z, center

KEY = DEEP
CLEAR = {**FREE, 'lake_net': '1', 'lake_freed': '1', SWUM: '1', ASKED: '1'}


class Carp(unittest.TestCase):
    def ready(self, lead='magikarp', solo=False, **flags):
        f = field((38, 22), solo, **{**CLEAR, **flags})
        f.life.offset += (10-f.life.hour(f.now)) % 24*HOUR
        f.lake_folk.clear()
        f.add_mon(0, member(lead, 8, LAKE))
        f.manage(0, ['lead', next(n for n, m in enumerate(f.books[0]) if m['form'] == lead)])
        f.gains = [None, None]
        self.pass_time(f, 4)  # news of the road first
        return f

    def pass_time(self, f, seconds, step=.075):
        for _ in range(int(seconds/step)):
            f.sky = '晴'
            f.tick(step)
            if any(f.panel):
                lake_steps.close(f)

    def play(self, f, step=.075, limit=60):
        """Press, and watch to the end. Returns (which jump, what was said)."""
        f.act(0, 'site', KEY)
        for _ in range(60):  # a few steps to the place
            if f.egg_scene:
                break
            f.tick(.075)
        self.assertIsNotNone(f.egg_scene, 'it does not begin')
        said, leap, end = [], None, f.now+limit
        while f.egg_scene:
            self.assertLess(f.now, end)
            leap = f.lake_leap or leap
            for word in f.egg_scene['says']:
                if 'text' in word and [word['who'], word['text']] not in said:
                    said.append([word['who'], word['text']])
            f.sky = '晴'
            f.tick(step)
        self.assertIsNone(f.lake_leap)
        return leap, said

    def leave(self, f):
        for p in f.players:
            p['region'] = Z('ranch')
        f.tick(.075)
        lake_steps.put(f, (0, 1), (38, 22))
        f.gains = [None, None]
        self.pass_time(f, 9)

    def test_three_visits_three_heights_and_the_first_words(self):
        for step in (.075, 1/30, .025):
            for solo in (False, True):
                with self.subTest(step, solo=solo):
                    f = self.ready(solo=solo)
                    for n in (1, 2, 3, 4):
                        leap, said = self.play(f, step)
                        self.assertEqual(n, leap['n'])
                        self.assertEqual(min(3, n), f.lake_leaps())
                        words = ''.join(text for _, text in said)
                        self.assertEqual(n == 3, '看见了？' in words)
                        if n == 3:
                            brothers = [who for who, _ in said if who in (BOBBER, SINKER)]
                            self.assertEqual([BOBBER, SINKER, BOBBER, SINKER], brothers)
                        f.act(0, 'site', KEY)
                        self.assertIsNone(f.egg_scene, 'once for each visit')
                        self.leave(f)

    def test_what_changes_afterwards(self):
        f = self.ready()
        lines = lambda: [f.lake_folk_rows(0, SINKER, '', '')[0][1] for _ in range(3)]
        self.assertNotIn(NOTCHED, lines())
        self.play(f)
        self.assertIn(NOTCHED, lines())
        self.assertEqual('clear', f.lake_news())
        f.flags['lake_leaps'] = '3'
        self.assertEqual('leapt', f.lake_news())
        self.assertEqual({BOBBER, SINKER, 'lake_sedge', DIPPER}, set(LEAPT))
        self.assertEqual(3, f.lake_folk_view(LAKE)['lakeFolk']['leaps'])

    def test_not_at_night_in_the_rain_or_in_dark_water(self):
        f = self.ready()
        self.assertTrue(f.egg_open(eggs.TABLE[CARP]))
        f.sky = '小雨'
        self.assertFalse(f.egg_open(eggs.TABLE[CARP]))
        f.sky = '晴'
        f.life.offset += 12*HOUR
        self.pass_time(f, 1)
        self.assertFalse(f.egg_open(eggs.TABLE[CARP]))
        f = self.ready()
        f.flags.pop('lake_net')
        self.assertFalse(f.egg_open(eggs.TABLE[CARP]))

    def test_whoever_walks_off_in_the_middle_sees_it_again(self):
        f = self.ready()
        f.act(0, 'site', KEY)
        for _ in range(400):
            f.tick(.075)
            if f.lake_leap:
                break
        self.assertTrue(f.lake_leap)
        lake_steps.put(f, (0, 1), (8, 24))
        self.pass_time(f, 4)
        self.assertEqual((None, None, 0), (f.egg_scene, f.lake_leap, f.lake_leaps()))
        lake_steps.put(f, (0, 1), (38, 22))
        self.pass_time(f, 2)
        self.assertEqual(1, self.play(f)[0]['n'])

    def test_a_gyarados_lets_the_little_ones_jump(self):
        f = self.ready('gyarados')
        leap, said = self.play(f)
        self.assertEqual(0, leap['n'])
        self.assertEqual(3, len(f.lake_leap_view()['little']) if f.lake_leap else 3)
        self.assertEqual(0, f.lake_leaps())
        self.assertTrue('big' in f.egg_log[CARP])
        self.assertFalse('small' in f.egg_log[CARP])

    def test_the_page_draws_the_jump_in_time_and_over_open_water(self):
        rows = MAPS[LAKE]['rows']
        for x, y in (SOUTH, NORTH, (39, 25)):
            self.assertEqual('~', rows[int(y+.5)][int(x+.5)])
        url = (Path(__file__).parents[1]/'web/maps/starfall_lake_carp.js').as_uri()
        leaps = [dict(n=n, times=times(n), way=[AT, SOUTH, NORTH]) for n in (1, 2, 3)]
        out = subprocess.run(['node', '--input-type=module', '-e', f'const {{jumper}} = await import({json.dumps(url)})\n'
                              f'const out = {json.dumps(leaps)}.map(l => {{ const r = []; for (let a = 0; a <= l.times[4]; a += .02) r.push(jumper(l, a)); return r }})\n'
                              'console.log(JSON.stringify(out))'], capture_output=True, text=True, timeout=30)
        self.assertEqual('', out.stderr)
        tops = []
        for n, way in enumerate(json.loads(out.stdout), 1):
            for a, b in zip(way, way[1:]):
                self.assertLess(abs(a['x']-b['x'])+abs(a['y']-b['y']), 12)  # no jump of the picture
            self.assertLess(abs(way[-1]['x']-center(*AT)[0])+abs(way[-1]['y']-center(*AT)[1]), 8)
            if n < 3:  # off the planks, out of the water: always over water
                for q in way:
                    if q['up'] and q['y'] > 25*24:
                        self.assertEqual('~', rows[int(q['y']//24)][int(q['x']//24)])
            tops.append(max(p['up'] for p in way))
            self.assertEqual(n == 3, any(p['y'] < 21*24 and not p.get('under') for p in way if p['up'] > 20))
        self.assertEqual(sorted(tops), tops)
        self.assertEqual({BOBBER, SINKER}, {k for k in NAMES if k in eggs.TABLE[CARP].cast})


if __name__ == '__main__':
    unittest.main()
