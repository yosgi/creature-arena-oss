"""Shipwreck Bay: the drawing and the ground agree, every look of the village can be painted, and the
things to do there work for one and for two.
"""
import json
import shutil
import subprocess
import unittest
from pathlib import Path

from activities import bay_play
from activities.map_play import SPOTS as PLAY
from stories import bay_data
from test_map_detail import Playing as Base
from world.maps import shipwreck_bay as bay
from world.regions import MAPS, PASSABLE, Z
from world.rooms import ROOMS, problems

BAY = Z('shipwreck_bay')
ROWS = MAPS[BAY]['rows']
WEB = Path(__file__).resolve().parents[1]/'web'


class Ground(unittest.TestCase):
    def test_drawing_has_the_size_of_a_map_and_known_letters(self):
        self.assertEqual({64}, {len(r) for r in bay.GROUND_PLAN})
        self.assertEqual(48, len(bay.GROUND_PLAN))
        self.assertLessEqual(set(''.join(bay.GROUND_PLAN)), {*bay.LAND, *'.,~+'})

    def test_nobody_walks_through_the_wreck(self):
        for y in range(31, 36):
            for x in range(28, 39):
                if bay.GROUND_PLAN[y][x] not in 'qg':
                    self.assertNotIn(ROWS[y][x], PASSABLE, (x, y))

    def test_the_deck_is_reached_by_the_gangplank_only(self):
        def open_at(x, y):
            return ROWS[y][x] in PASSABLE
        deck = {(x, y) for y, line in enumerate(bay.GROUND_PLAN) for x, c in enumerate(line) if c == 'q' and open_at(x, y)}
        plank, seen, todo = (38, 32), {(38, 32)}, [(38, 32)]
        self.assertTrue(open_at(*plank) and open_at(39, 32))
        while todo:
            x, y = todo.pop()
            for cell in ((x+1, y), (x-1, y), (x, y+1), (x, y-1)):
                if cell in deck and cell not in seen:
                    seen.add(cell)
                    todo.append(cell)
        self.assertEqual(deck, seen-{plank})  # every board of it can be reached
        for x, y in deck:
            for i in (-1, 0, 1):
                for j in (-1, 0, 1):
                    cell = (x+i, y+j)
                    if cell not in deck and cell != plank:
                        self.assertFalse(open_at(*cell) and cell != (39, 32), ((x, y), cell))

    def test_things_stand_on_loose_ground_and_not_in_each_other(self):
        taken = {}
        for kind, x, y, *_ in bay.PROPS:
            for cell in bay.footprint(kind, x, y):
                self.assertIn(bay.GROUND_PLAN[cell[1]][cell[0]], 'q' if kind == 'sb_helm' else '.,df', (kind, cell))
                self.assertNotIn(cell, taken, (kind, taken.get(cell)))
                taken[cell] = kind

    def test_one_can_stand_where_there_is_something_to_do(self):
        for row in bay.PLAY:
            x, y = row['at']
            self.assertIn(ROWS[y][x], PASSABLE, row['id'])

    def test_a_trodden_way_leads_past_the_sail_from_both_sides(self):
        trodden = {(x, y) for y, line in enumerate(bay.GROUND_PLAN) for x, c in enumerate(line) if c == 'd' and ROWS[y][x] in PASSABLE}
        x, y = next(p['at'] for p in bay.PLAY if p['id'] == 'bay_sail')
        seen, todo = {(x, y)}, [(x, y)]
        while todo:
            u, v = todo.pop()
            for near in ((u+1, v), (u-1, v), (u, v+1), (u, v-1)):
                if near in trodden and near not in seen:
                    seen.add(near)
                    todo.append(near)
        self.assertLessEqual({(x, y), (46, 10), (45, 19)}, seen, 'from the old ship, and from the rope walk')

    def test_plan_of_the_hold(self):
        self.assertEqual([], problems(ROOMS['room.wreck_hold']))


@unittest.skipUnless(shutil.which('node'), 'needs Node')
class Pictures(unittest.TestCase):
    def node(self, script):
        done = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=120)
        self.assertEqual(0, done.returncode, done.stderr[-800:])
        return json.loads(done.stdout)

    def test_every_hut_in_every_state_and_each_differs(self):
        states = ['whole', 'burning', 'collapsed', 'charred', 'out', 'saved', 'tent', 'frame', 'mend', 'fixed']
        out = self.node(f"""
            import {{ createHash }} from 'crypto'
            const {{ paintHut }} = await import('file://{WEB}/maps/shipwreck_bay_huts.js'), out = {{}}
            for (let n = 0; n < 5; n++) for (const s of {json.dumps(states)}) out[n + s] = createHash('md5').update(paintHut(n, s).data).digest('hex')
            console.log(JSON.stringify(out))""")
        for n in range(5):
            self.assertEqual(len(states), len({out[f'{n}{s}'] for s in states}), n)

    def test_no_burnt_house_gets_its_walls_back(self):
        """After the rain a house that had fallen in stood there again with walls and a door."""
        rows = [bay_data.BEFORE, *bay_data.DAMAGE]
        tops = self.node(f"""
            const {{ paintHut }} = await import('file://{WEB}/maps/shipwreck_bay_huts.js'), out = {{}}
            for (let n = 0; n < 5; n++) for (const s of ['whole', 'burning', 'collapsed', 'charred', 'out']) {{
              const p = paintHut(n, s); let solid = 0
              for (let k = 3; k < p.data.length; k += 4) solid += p.data[k] > 200
              out[n + s] = solid
            }}
            console.log(JSON.stringify(out))""")
        for n in range(5):
            seen = [tops[f'{n}{row[n]}'] for row in rows] + [tops[f'{n}out']]
            for before, after in zip(seen, seen[1:]):
                self.assertLessEqual(after, before, (n, seen))

    def test_story_things_of_the_bay_can_be_painted(self):
        """An undefined helper in bay_art.js once stopped the whole picture as soon as the mast came into view."""
        failed = self.node(f"""
            const ctx = new Proxy({{}}, {{ set: (o, k, v) => (o[k] = v, true), get: (o, k) => k in o ? o[k]
              : /ImageData$/.test(String(k)) && k !== 'putImageData' ? (...a) => ({{ data: new Uint8ClampedArray(a.at(-2) * a.at(-1) * 4) }}) : () => ({{ addColorStop() {{}} }}) }})
            globalThis.OffscreenCanvas = class {{ constructor(w, h) {{ this.width = w; this.height = h }} getContext() {{ return ctx }} }}
            const A = await import('file://{WEB}/bay_art.js'), failed = []
            for (const name of ['net', 'flatNet', 'mast', 'cageBack', 'cageFront', 'cageDoor', 'barrelBack', 'barrel', 'stone', 'boat', 'plank', 'well', 'rack', 'hay', 'ashes', 'scorch', 'bell', 'crate', 'blanket', 'oldPhoto'])
              try {{ A[name]() }} catch (e) {{ failed.push(name + ': ' + e.message) }}
            console.log(JSON.stringify(failed))""")
        self.assertEqual([], failed)


class Things(Base):
    def turn_to(self, key, i=0):
        s = PLAY[key]
        self.f.now += 1
        bay_play.HANDLERS[s['do']](self.f, i, s)
        row = {}
        bay_play.VIEWS[s['do']](self.f, row, s)
        return row

    def test_rope_becomes_the_handrail_and_stays(self):
        for piece in range(1, bay_play.PIECES+1):
            for _ in range(bay_play.TURNS):
                row = self.turn_to('bay_rope')
            self.assertEqual(piece, row['n'])
        self.assertEqual(str(bay_play.PIECES), self.f.flags[bay_play.ROPE])
        self.assertTrue(self.f.want_save)
        self.assertEqual(bay_play.PIECES, self.turn_to('bay_rope')['n'])  # never more than there is boardwalk

    def test_two_turn_the_wheel_twice_as_fast(self):
        self.turn_to('bay_rope', 0)
        self.assertEqual(3, self.turn_to('bay_rope', 1)['turn'])

    def test_patches_stay_on_the_sail_and_never_exceed_its_holes(self):
        self.f.life.night = lambda now: False
        self.assertEqual([1, 2, 3], [self.turn_to('bay_sail')['n'] for _ in range(3)])
        self.assertEqual(5, self.turn_to('bay_sail', 1)['n'])  # two sew twice as fast
        for _ in range(9):
            row = self.turn_to('bay_sail')
        self.assertEqual((bay_play.HOLES, str(bay_play.HOLES)), (row['n'], self.f.flags[bay_play.SAIL]))
        self.assertEqual('看看', row['verb'])  # nothing is left to sew

    def test_by_night_the_sail_shows_shadows_and_nobody_sews(self):
        self.f.life.night = lambda now: True
        rows = [self.turn_to('bay_sail') for _ in range(5)]
        self.assertEqual([0, 1, 2, 3, 0], [r['shade'] for r in rows])
        self.assertEqual({(0, '比手影')}, {(r['n'], r['verb']) for r in rows})
        self.assertEqual(len(bay_play.SHADOWS), self.turn_to('bay_sail', 1)['shade'])
        self.f.life.night = lambda now: False
        self.assertNotIn('shade', self.turn_to('bay_sail'))

    def test_a_broken_save_starts_without_rope(self):
        for value in ('x', None, '-3', 7):
            self.f.flags[bay_play.ROPE] = value
            self.assertEqual(0, bay_play.count(self.f))

    def test_salt_clams_and_the_hull_answer_every_time(self):
        for key in ('bay_salt', 'bay_clam', 'bay_knock', 'bay_helm', 'bay_bottles'):
            self.assertEqual([1, 2, 3], [self.turn_to(key)['n'] for _ in range(3)], key)

    def test_nobody_laughs_in_the_hull_while_the_village_burns(self):
        said = []
        self.f.share = lambda i, text: said.append(str(text))
        for calm in (False, True):
            self.f.bay_calm = lambda calm=calm: calm
            for _ in bay_play.ANSWERS:
                self.turn_to('bay_knock')
        n = len(bay_play.ANSWERS)
        self.assertEqual(1, len(set(said[:n])))
        self.assertFalse(set(said[:n]) & set(bay_play.ANSWERS))
        self.assertEqual(set(bay_play.ANSWERS), set(said[n:]))


del Base

if __name__ == '__main__':
    unittest.main()
