"""Red Rock Valley: the drawing and the ground agree, everything of the village can be painted, and the things to do
there work for one and for two."""
import json
import shutil
import subprocess
import unittest
from collections import deque
from pathlib import Path

from activities import valley_play as play
from activities.life import HOUR
from activities.map_play import SPOTS as PLAY
from test_map_detail import Playing as Base
from world.maps import red_rock_valley as valley
from world.regions import GATES, MAPS, PASSABLE, Z

VALLEY = Z('red_rock_valley')
ROWS = MAPS[VALLEY]['rows']
WEB = Path(__file__).resolve().parents[1]/'web'


class Ground(unittest.TestCase):
    def test_drawing_has_the_size_of_a_map(self):
        self.assertEqual({64}, {len(r) for r in valley.GROUND_PLAN})
        self.assertEqual(48, len(valley.GROUND_PLAN))

    def test_every_place_to_stand_is_reached_from_every_way_in(self):
        ground = {(x, y) for y, row in enumerate(ROWS) for x, c in enumerate(row) if c in PASSABLE}
        ground -= {c for kind, x, y, *_ in valley.PROPS for c in valley.footprint(kind, x, y)}
        g = GATES[VALLEY][0]
        seen, todo = {(g['x'], g['y'])}, deque([(g['x'], g['y'])])
        while todo:
            x, y = todo.popleft()
            for q in ((x+1, y), (x-1, y), (x, y+1), (x, y-1)):
                if q in ground and q not in seen:
                    seen.add(q)
                    todo.append(q)
        self.assertEqual(set(), ground-seen)
        self.assertLessEqual({(g['x'], g['y']) for g in GATES[VALLEY]}, seen)
        self.assertLessEqual({p['at'] for p in valley.PLAY}, seen)

    def test_things_do_not_stand_in_each_other(self):
        taken = {}
        for kind, x, y, *_ in valley.PROPS:
            for cell in valley.footprint(kind, x, y):
                self.assertNotIn(cell, taken, (kind, taken.get(cell)))
                taken[cell] = kind


@unittest.skipUnless(shutil.which('node'), 'needs Node')
class Pictures(unittest.TestCase):
    def test_everything_of_the_village_can_be_painted(self):
        done = subprocess.run(['node', '--input-type=module', '-e', f"""
            const {{ Pix }} = await import('file://{WEB}/maps/pix.js')
            const {{ VILLAGE_PROPS }} = await import('file://{WEB}/maps/red_rock_valley_village.js')
            const bare = Object.entries(VILLAGE_PROPS).filter(([, [w, h, x, y, f]]) => {{
              const p = new Pix(w, h, x, y); f(p, 0); return !p.data.some((v, n) => n % 4 === 3 && v === 255) }}).map(([k]) => k)
            await import('file://{WEB}/valley.js')
            console.log(JSON.stringify([Object.keys(VILLAGE_PROPS).length, bare]))"""], capture_output=True, text=True, timeout=120)
        self.assertEqual(0, done.returncode, done.stderr[-800:])
        count, bare = json.loads(done.stdout)
        self.assertGreater(count, 8)
        self.assertEqual([], bare)


class Things(Base):
    def setUp(self):
        super().setUp()
        self.said = []
        self.f.share = lambda i, text: self.said.append(str(text))

    def turn_to(self, key, i=0, wait=9):
        s, f = PLAY[key], self.f
        f.now += wait
        play.HANDLERS[s['do']](f, i, s)
        row = {}
        play.VIEWS[s['do']](f, row, s)
        return row

    def test_an_egg_is_runny_done_or_burst(self):
        for wait, egg in ((2, 0), (9, 1), (30, 2)):
            self.assertEqual('提上来', self.turn_to('rr_boil', wait=99)['verb'])
            self.assertEqual(egg, self.turn_to('rr_boil', wait=wait)['egg'])

    def test_a_forgotten_basket_is_empty_again(self):
        self.turn_to('rr_boil')
        self.assertEqual('提上来', self.turn_to('rr_boil', wait=play.GONE+1)['verb'])

    def test_the_horse_stays_on_its_feet(self):
        self.assertEqual((1, '推一推'), tuple(self.turn_to('rr_toy').values()))
        self.assertEqual('1', self.f.flags[play.HORSE])
        self.assertTrue(self.f.want_save)

    def test_two_bottles_with_five_layers_each_and_never_alike(self):
        for _ in range(play.FULL+2):
            for i in (0, 1):
                row = self.turn_to('rr_sand', i)
        a, b = row['jars']
        self.assertEqual((play.FULL, play.FULL), (len(a), len(b)))
        self.assertNotEqual(a, b)
        self.assertEqual('看看', row['verb'])

    def test_a_broken_save_starts_with_an_empty_bottle(self):
        for value in ('x', None, '99', 7, '0123456'):
            self.f.flags[play.BOTTLE % 0] = value
            self.assertEqual('', play.layers(self.f, 0))

    def test_five_stones_five_sounds(self):
        self.assertEqual(5, len({self.turn_to('rr_lith')['k'] for _ in range(5)}))
        self.turn_to('rr_lith', 0)
        self.turn_to('rr_lith', 1, wait=1)
        self.assertIn('一高一低', self.said[-1])

    def test_the_scarecrow_gets_its_hat_the_day_after(self):
        self.assertEqual(1, self.turn_to('rr_row')['n'])
        self.assertEqual(1, self.turn_to('rr_row')['n'])
        self.f.life.offset += 24*HOUR
        self.assertEqual(2, self.turn_to('rr_row')['n'])


for name in dir(Base):  # its own tests run in test_map_detail
    if name.startswith('test_'):
        setattr(Things, name, None)
del Base

if __name__ == '__main__':
    unittest.main()
