"""The map of the ranch: its small things for one and for two, the walls that stop a horse and the
rails that do not, and the flock that follows the clock of the day.
"""
import json
import subprocess
import unittest
from collections import deque
from pathlib import Path
from unittest import mock

from activities import map_play as P
from activities import steeds
from activities.life import HOUR
from world import map_detail as D
from world.regions import GATES, MAPS, OUTDOORS, PASSABLE, Z, center, clear, neighbours

from picture import draw, game
from test_mounts import field
from test_shared_looks import every_place

WEB = Path(__file__).parents[1] / 'web'
RANCH = Z('ranch')
HERE = {k: s for k, s in P.SPOTS.items() if s['z'] == RANCH}


def node(js):
    # Through standard input: Linux allows only 128 KB for one argument.
    out = subprocess.run(['node', '--input-type=module', '-'], input=js, capture_output=True, text=True, timeout=60)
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
        pens = {'fold': (16, 19), 'pasture': (10, 36), 'riding': (24, 38), 'lambs': (42, 38), 'gym': (23, 11),
                'hay meadow': (8, 11), 'orchard': (56, 7), 'terrace': (42, 13), 'marsh': (56, 40)}
        for name, cell in {**pens, **{k: s['at'] for k, s in HERE.items()}}.items():
            self.assertIn(cell, seen, name)

    def test_at_least_six_things_to_do_and_none_far_from_the_next(self):
        self.assertGreaterEqual(len(HERE), 6)
        self.assertGreaterEqual(len({s['verb'] for s in HERE.values()}), 6)

    def test_the_wooden_rails_can_be_jumped_and_the_stone_walls_cannot(self):
        kinds = {p[0] for p in D.PROPS['ranch']}
        # Everything painted red and white can be jumped, and nothing else.
        self.assertEqual({'jumprail', 'jumpside'}, kinds & set(steeds.LOW))
        self.assertFalse({'stonewall', 'wattle', 'bank'} & set(steeds.LOW))

    def test_whoever_stands_at_the_north_gate_is_drawn_before_it(self):
        sort = node(f'''
          import {{ scene }} from {json.dumps((WEB / 'maps/ranch_motion.js').as_uri())}
          const any = new Proxy(function () {{}}, {{ get: (_, k) => k === Symbol.toPrimitive ? () => 0 : any, apply: () => any, set: () => true }})
          const objects = [], view = {{ x: 32*24-240, y: 0, w: 480, h: 270 }}
          scene({{ c: any, art: any, ids: {{}}, t: 1, objects, dark: 0, wet: 0, row: id => id === 'ranch_north' && {{}}, view }})
          console.log(JSON.stringify(objects.map(o => o[0])))''')
        self.assertIn(3*24+14, sort)
        self.assertLess(3*24+14, center(32, 4)[1]-12)  # the highest that feet get in the row before it

    def test_the_way_of_the_flock_is_open(self):
        """The sheep are drawn on this line, so no wall may stand on it."""
        rows = MAPS[RANCH]['rows']
        for y in range(20, 34):
            self.assertIn(rows[y][15], '.=,', y)

    def test_nobody_walks_onto_a_roof(self):
        for kind, cells in {'stable': [(20+x, y) for x in range(6) for y in (27, 28)], 'leanto': [(45+x, 39) for x in range(3)],
                            'bedshed': [(43+x, 26) for x in range(3)]}.items():
            for x, y in cells:
                self.assertFalse(clear(center(x, y), RANCH, ()), (kind, x, y))
        houses = [g for g in GATES[RANCH] if g['to'] >= OUTDOORS]
        self.assertEqual(6, len(houses))
        for g in houses:  # the row above the walls: feet there would stand in the middle of the roof
            for x in (g['x']-1, g['x'], g['x']+1):
                self.assertFalse(clear(center(x, g['y']-4), RANCH, ()), (x, g['y']-4))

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

    def test_whoever_stands_behind_a_tall_picture_can_be_seen(self):
        """Every picture somebody can disappear behind is handed over whole to world/reveal.js."""
        rows = [list(p) for p in D.PROPS['ranch']]
        size, front, drawn = node(f'''
          globalThis.ImageData = class {{}}
          globalThis.document = {{ createElement: () => ({{ getContext: () => ({{ putImageData() {{}} }}) }}) }}
          const props = (await import({json.dumps((WEB / 'maps/ranch_things.js').as_uri())})).default
          const detail = await import({json.dumps((WEB / 'map_detail.js').as_uri())})
          const things = {json.dumps(rows)}, front = []
          let objects
          // One frame paints only a few pictures.
          for (let t = 0; t < 400; t++) {{
            front.length = 0; objects = []
            detail.things({{ t, objects, look: {{ things }}, view: {{ x: 0, y: 0, w: 1536, h: 1152 }}, region: 0, id: '', rest: [], people: [], row: () => null,
              front: (v, img, left, top, w, h) => front.push([v, left, top, w, h]) }})
            if (objects.length >= things.length) break
          }}
          const size = Object.fromEntries(Object.entries(props).map(([k, p]) => [k, p.slice(0, 4)]))
          console.log(JSON.stringify([size, front, objects.length]))''')
        self.assertGreaterEqual(drawn, len(rows))
        given = {tuple(q) for q in front}
        for kind, x, y, *_ in rows:
            w, h, ax, ay = size.get(kind, (0, 0, 0, 0))
            if ay >= 30 and kind != 'valleylights':  # those are far down in the valley
                with self.subTest(kind, x=x, y=y):
                    self.assertIn((y*24+21, x*24+12-ax, y*24+21-ay, w, h), given)

    def test_hints_keep_clear_of_the_thing_itself_and_not_of_the_wall_beside_it(self):
        spots = {k: s['at'] for k, s in HERE.items()}
        got = node(f'''
          globalThis.ImageData = class {{}}
          globalThis.document = {{ createElement: () => ({{ getContext: () => ({{ putImageData() {{}} }}) }}) }}
          const props = (await import({json.dumps((WEB / 'maps/ranch_things.js').as_uri())})).default
          const detail = await import({json.dumps((WEB / 'map_detail.js').as_uri())})
          const things = {json.dumps([list(p) for p in D.PROPS['ranch']])}, spots = {json.dumps(spots)}, out = {{}}
          for (const [kind, , , v = 0] of things) if (props[kind]) detail.baked(kind + ':' + v, {{ w: props[kind][0], h: props[kind][1], ax: props[kind][2], ay: props[kind][3] }})
          for (const [k, [x, y]] of Object.entries(spots)) {{ const q = detail.thingAt({{ things }}, x * 24 + 12, y * 24 + 21); out[k] = q && things.find(([kind, i, j]) => props[kind] && j * 24 + 21 === q.y && i * 24 + 12 - props[kind][2] + props[kind][0] / 2 === q.x)[0] + (q.free ? '' : '!') }}
          console.log(JSON.stringify(out))''')
        self.assertEqual({'ranch_wall': None, 'ranch_view': None, 'ranch_wool': 'woolheap', 'ranch_line': 'woolline',
                          'ranch_bucket': 'feedpost', 'ranch_harp': 'windharp', 'ranch_churn': 'churn',
                          'ranch_cheese': 'cellar', 'ranch_herbs': 'herbtable', 'ranch_bottle': 'bottles',
                          'ranch_stones': None, 'ranch_reeds': 'reedbench', 'ranch_hay': 'haycock',
                          'ranch_boots': 'napstack', 'ranch_north': None,
                          'ranch_south': None, 'ranch_east': 'lakerope', 'ranch_milestone': 'milestone', 'ranch_hive': None,
                          'ranch_wash': 'sheepwash', 'ranch_kennel': 'kennel', 'ranch_pump': 'windpump'}, got)

    def test_the_number_damai_thinks_of_covers_nobody_behind_him(self):
        """At his usual place while nobody is there, else beside his head."""
        got = node(f'''
          const L = await import({json.dumps((WEB / 'world/labels.js').as_uri())}), P = await import({json.dumps((WEB / 'ranch_people.js').as_uri())})
          const c = new Proxy({{}}, {{ get: () => () => {{}}, set: () => true }}), art = {{ rect() {{}}, oval() {{}} }}, out = []
          for (const [n, people] of [[], [[200, 178]], [[200, 178], [226, 200]]].entries()) {{
            L.begin(0, 'both', {{ x: 0, y: 0, w: 400, h: 300 }}, 10 + n * 2, [])
            const faces = people.flatMap(([x, y]) => L.person(x, y, 0, 14))
            faces.forEach(L.keepFree)
            P.thought(art, c, 200, 200, 5, false)
            const box = L.taken().at(-1)
            out.push([box[0] === 179 && box[1] === 144, L.covers(box[0], box[1], 38, 20, faces)])
          }}
          console.log(JSON.stringify(out))''')
        self.assertEqual([[True, 0], [False, 0], [False, 0]], got)

    def test_no_number_without_damai_in_the_picture(self):
        """Whoever stands south of him sees his paws at most: then no cloud sticks to the edge."""
        got = node(f'''
          const L = await import({json.dumps((WEB / 'world/labels.js').as_uri())}), P = await import({json.dumps((WEB / 'ranch_people.js').as_uri())})
          const c = new Proxy({{}}, {{ get: () => () => {{}}, set: () => true }}), art = {{ rect() {{}}, oval() {{}} }}
          const drawn = (x, y, half = null, n = 0) => {{ // the upper left corner of the view; his feet are at 324, 621
            L.begin(0, half ? 0 : 'both', {{ x, y, w: 450, h: 253 }}, 10 + n * 2, [], half)
            const before = L.taken().length; P.thought(art, c, 324, 621, 5, false); return L.taken().length > before
          }}
          const west = [[0, 0], [150, 0], [150, 253], [0, 253]]
          console.log(JSON.stringify([drawn(99, 500), drawn(99, 598), drawn(99, 612), drawn(99, 640), drawn(99, 380), drawn(99, 340),
            drawn(340, 500), drawn(250, 500, west, 9), drawn(99, 500, west, 19)]))''')
        self.assertEqual([True, True, False, False, True, False, False, True, False], got)

    def test_corners_of_the_wattle_fences_meet(self):
        pieces = {(x, y): v-10 for k, x, y, v in (p for p in D.PROPS['ranch'] if p[0] == 'wattle')}
        for (x, y), mask in pieces.items():
            for bit, back, q in ((1, 2, (x+1, y)), (2, 1, (x-1, y)), (4, 8, (x, y-1)), (8, 4, (x, y+1))):
                self.assertEqual(bool(mask & bit), q in pieces)
                if q in pieces:
                    self.assertTrue(pieces[q] & back)
        self.assertEqual(9, pieces[36, 33])
        self.assertEqual(6, pieces[48, 43])

    def test_the_gym_stands_on_the_hill_above_the_yard(self):
        door = next(b for b in MAPS[RANCH]['buildings'] if b[2] == 'gym_wind')
        self.assertEqual((23, 10), tuple(door[:2]))


def noon(f):
    f.life.offset += (12-f.life.hour(f.now)) % 24*HOUR


class Hands(unittest.TestCase):
    """People with their hands on something: part of their own picture, never across a face."""

    def test_hands_reach_no_further_than_an_arm_and_stay_off_the_face(self):
        work = {k: dict(at=s['at'], work=s['work'], hold=s.get('hold', P.WORK_TIME)) for k, s in HERE.items() if 'work' in s}
        bad = node(f'''
          const {{ hands, places }} = await import({json.dumps((WEB / 'maps/ranch_motion.js').as_uri())}), work = {json.dumps(work)}, bad = []
          for (const [id, {{ at, work: two, hold }}] of Object.entries(work)) for (const both of [0, 1]) for (let n = 0; n < 8; n++) for (let s = .1; s < hold; s += .05) {{
            const row = {{ n, by: both ? [[0, s, 0, 0, 0, 0], [1, s, 0, 0, 0, 1]] : [[0, s, 0, 0, 0, 0]] }}, stand = []
            for (const side of both ? [0, 1] : [0]) {{
              const [dx, dy, way] = two[side], x = places[id]?.(side, row) ?? at[0] * 24 + 12 + dx, y = at[1] * 24 + 12 + dy
              const q = hands[id]({{ art: {{}}, t: 40 + s }}, x, y, s, side, row), [lx, ly] = q.lean || [0, 0], face = q.face ?? way
              stand.push([x + lx, y + ly])
              for (const h of q.hands || []) if (h) {{
                const u = h[0] - x - lx, v = h[1] - y - ly
                if (Math.abs(u) > 13 || v < -24 || v > 0) bad.push([id, 'far', side, s, u, v])
                if (v < -10.5 && Math.abs(u) < 8) bad.push([id, 'face', side, s, u, v])
                if (face === 6 && u < -10 || face === 2 && u > 10) bad.push([id, 'behind', side, s, u, v])
              }}
            }}
            if (both && Math.abs(stand[0][0] - stand[1][0]) < 24 && Math.abs(stand[0][1] - stand[1][1]) < 24) bad.push([id, 'close', s, ...stand.flat()])
          }}
          console.log(JSON.stringify(bad.slice(0, 4)))''')
        self.assertEqual([], bad)

    def test_a_raised_hand_leaves_every_pixel_of_the_face(self):
        same, skin = node(f'''
          const T = await import({json.dumps((WEB / 'trainer_art.js').as_uri())}), out = [[], []]
          const spec = {{ ...T.lookOf(0), hat: null }}
          const draw = (way, hands) => {{ const dots = {{}}, g = {{ fillRect(x, y) {{ dots[x + ',' + y] = this.fillStyle }} }}; T.paintReach(g, spec, way, hands); return dots }}
          for (const way of [0, 1, 2, 3]) {{
            const rest = draw(way, [null, null]), d = way === 0 ? 1 : -1
            for (const hands of [[[d * 10, -20], null], [[d * 9, -14], [d * 9, -10]], [[d * 8, -9], null]]) {{
              const now = draw(way, hands), [u, v] = hands[0]
              out[0].push(Object.keys(rest).filter(k => {{ const [x, y] = k.split(',').map(Number); return Math.abs(x + .5 - T.CELL / 2) < 5 && y > 10 && y < 20 && rest[k] !== now[k] }}).length)
              out[1].push(now[T.CELL / 2 - 1 + u + ',' + (31 + v)] === spec.skin || way === 1 ? '' : [way, u, v, now[T.CELL / 2 - 1 + u + ',' + (31 + v)], spec.skin].join())
            }}
          }}
          console.log(JSON.stringify(out))''')
        self.assertEqual({0}, set(same))
        self.assertEqual({''}, set(skin))

    def test_two_beside_the_old_dog_or_the_ewe_stand_left_and_right(self):
        got = node(f'''
          const P = await import({json.dumps((WEB / 'ranch_people.js').as_uri())}), out = []
          const trip = {{ ranch: {{}}, spots: [{{ id: 'farm_dog', x: 10, y: 10, z: 3 }}, {{ id: 'farm_ewe', x: 20, y: 10, z: 3 }}] }}
          let t = 50
          for (const [id, u] of [['farm_dog', 252], ['farm_ewe', 492]]) for (const at of [[[u, 262], [u, 262]], [[u + 9, 270], [u - 3, 270]], [[u, 262], null]]) {{
            let one, two
            for (let n = 0; n < 60; n++) {{ t += .05; one = P.beside(trip, id, 0, at, 3, t); two = at[1] && P.beside(trip, id, 1, at, 3, t) }}
            out.push([one[0] - u, one[3], two ? two[0] - u : null])
            for (let n = 0; n < 60; n++) {{ t += .05; one = P.beside(trip, '', 0, at, 3, t); two = at[1] && P.beside(trip, '', 1, at, 3, t) }}
            out.push([one, two])
          }}
          console.log(JSON.stringify(out))''')
        for n, (one, *_) in enumerate(got[1::2]):
            self.assertIsNone(one, n)
        self.assertEqual([[-25, 6, 25], [25, 2, -25], [25, 2, None], [-31, 6, 31], [31, 2, -31], [31, 2, None]], got[::2])


class Play(unittest.TestCase):
    def setUp(self):
        self.f = field(False, None)
        noon(self.f)

    def use(self, key, seat=0):
        f = self.f
        f.players[seat].update(region=RANCH, pos=list(center(*HERE[key]['at'])))
        f.play_use(seat, key)
        f.play_say(f.now+9)  # some speak only when it has happened
        return f.notices[seat][1]

    def row(self, key):
        return next(p for p in self.f.view(0)['play'] if p['id'] == key)

    def test_each_try_says_the_next_line(self):
        for key, s in HERE.items():
            if s['do'] != 'try':
                continue
            with self.subTest(key):
                noon(self.f)  # some have other words in the evening
                said = []
                for _ in s['turns']:
                    said.append(self.use(key))
                    self.f.now += 6
                self.assertEqual(list(s['turns']), said)
                self.assertEqual(len(s['turns'])-1, self.row(key)['n'])
                self.assertNotIn('two', self.row(key))

    def test_the_hops_are_counted_after_the_stone(self):
        f = self.f
        self.assertEqual(len(HERE['ranch_stones']['turns']), len(HERE['ranch_stones']['turns_rain']))
        f.players[0].update(region=RANCH, pos=list(center(*HERE['ranch_stones']['at'])))
        f.notices[0] = [0, '', None]
        f.play_use(0, 'ranch_stones')
        f.play_say(f.now+1)
        self.assertEqual('', f.notices[0][1])
        f.play_say(f.now+2)
        self.assertIn(f.notices[0][1], (*HERE['ranch_stones']['turns'], *HERE['ranch_stones']['turns_rain']))

    def test_nobody_hears_of_a_stone_they_walked_away_from(self):
        f = self.f
        for leave in (lambda: f.players[0].update(pos=list(center(40, 20))), lambda: f.fights.__setitem__(0, object())):
            f.players[0].update(region=RANCH, pos=list(center(*HERE['ranch_stones']['at'])))
            f.notices[0] = [0, '', None]
            f.play_use(0, 'ranch_stones')
            leave()
            f.play_say(f.now+.1)
            f.fights[0] = None
            f.play_say(f.now+9)
            self.assertEqual(('', []), (f.notices[0][1], f.play_words))

    def test_both_at_once_is_something_else(self):
        for key, s in HERE.items():
            if s['do'] != 'try':
                continue
            with self.subTest(key):
                self.f.now += 60
                noon(self.f)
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

    def at_hour(self, hour):
        self.f.life.offset += (hour-self.f.life.hour(self.f.now)) % 24*HOUR

    def test_nobody_comes_running_when_the_sheep_are_at_home(self):
        for key, hour in (('ranch_bucket', 23), ('ranch_bucket', 6), ('ranch_bottle', 22), ('ranch_bottle', 3)):
            with self.subTest(key, hour=hour):
                self.at_hour(hour)
                self.f.now += 9
                words = HERE[key]['words'](hour*60) if key == 'ranch_bucket' else HERE[key]['hours'][0][2]
                self.assertIn(self.use(key, 0), words)
                self.f.now += 1
                self.assertIn(self.use(key, 1), words)  # nor for two
                self.assertNotIn('two', self.row(key))
        self.at_hour(9)
        self.assertIn(self.use('ranch_bucket'), HERE['ranch_bucket']['turns'])

    def test_the_words_on_the_wall_follow_the_flock(self):
        said = []
        for hour in (12, 17.5, 21):
            self.at_hour(hour)
            said.append(self.use('ranch_wall'))
            self.f.play_stand(0)
        self.assertEqual([HERE['ranch_wall']['lines']['day'], HERE['ranch_wall']['hours'][0][2],
                          HERE['ranch_wall']['lines']['night']], said)

    def test_two_at_one_thing_work_on_different_sides(self):
        for key, s in HERE.items():
            if 'work' not in s:
                continue
            with self.subTest(key):
                self.f.now += 60
                noon(self.f)
                self.use(key, 0)
                self.f.now += .5
                self.use(key, 1)
                by = self.row(key)['by']
                self.assertEqual([0, 1], sorted(b[0] for b in by))
                self.assertEqual({0, 1}, {b[5] for b in by})
                self.f.players[0]['pos'][1] += 9  # whoever walks away lets go
                self.assertEqual([1], [b[0] for b in self.row(key)['by']])
                self.f.now += 6
                self.assertNotIn('by', self.row(key))

    def test_whoever_looks_into_the_valley_faces_it_and_the_picture_goes_there(self):
        self.use('ranch_view')
        row = self.row('ranch_view')
        self.assertEqual(1, self.f.players[0]['face'])
        self.assertEqual(0, row['by'][0][0])
        moved = node(f'''
          const m = await import({json.dumps((WEB / 'map_detail.js').as_uri())}), row = {json.dumps(row)}
          let at; for (let i = 0; i < 40; i++) at = m.gaze([row], 0, 132, 684, i / 20, false)
          const alone = m.gaze([row], 1, 132, 684, 2, false); let back; delete row.by
          for (let i = 0; i < 40; i++) back = m.gaze([row], 0, 132, 684, 2 + i / 20, false)
          console.log(JSON.stringify([at, alone, back]))''')
        # Down into the valley, but whoever looks stays well inside the picture (180 px from its middle to the top).
        feet = 684+row['by'][0][3]
        self.assertGreater(moved[0][1], feet+40)
        self.assertLess(moved[0][1], feet+75)
        self.assertEqual([[132, 684]]*2, moved[1:])

    def test_nobody_gets_round_a_closed_road(self):
        """Behind each closed gate lies only the road into the wood: no step leads past the bars or the rope."""
        from stories.ranch import ROPE_POSTS
        f, rows = field(True, None), MAPS[RANCH]['rows']
        ends = {(32, 3), (32, 43), (61, 24)}
        self.assertLessEqual(ends, {(g['x'], g['y']) for g in GATES[RANCH]})
        f.tide_story['active'] = True
        with mock.patch.object(f, 'gate_open', lambda *a: False):
            walls = set(f.walls(0, RANCH))
        self.assertLessEqual(ROPE_POSTS, walls)
        seen, todo = {(32, 24)}, deque([(32, 24)])
        while todo:
            x, y = todo.popleft()
            for q in ((x+1, y), (x-1, y), (x, y+1), (x, y-1)):
                if q not in seen and q not in walls and rows[q[1]][q[0]] in PASSABLE:
                    seen.add(q)
                    todo.append(q)
        self.assertFalse(seen & ends)
        self.assertFalse([q for q in seen if q[1] < 3 and 26 <= q[0] <= 38 or q[1] > 42 and q[0] > 26 and q[0] < 38 or q[0] > 61])

    def test_closed_roads_have_a_gate_until_they_open(self):
        ids = {'ranch_north', 'ranch_south', 'ranch_east'}
        shown = lambda: {p['id'] for p in self.f.view(0)['play']} & ids
        self.f.players[0]['region'] = RANCH
        with mock.patch.object(self.f, 'gate_open', lambda *a: False):
            self.assertEqual(ids, shown())
            self.assertEqual(HERE['ranch_north']['lines']['day'], self.use('ranch_north'))
        with mock.patch.object(self.f, 'gate_open', lambda *a: True):
            self.assertEqual(set(), shown())
            self.assertIsNone(self.f.play_near(0, 'ranch_north'))
        rows = MAPS[RANCH]['rows']
        for x, y in ((31, 3), (33, 3), (31, 43), (33, 43)):  # no way round the gate
            self.assertNotIn(rows[y][x], PASSABLE)

    def test_words_go_with_the_weather(self):
        for key in ('ranch_boots', 'ranch_stones'):
            self.f.rung.clear()
            with mock.patch.object(self.f, 'sky', '小雨'):
                self.assertEqual(HERE[key]['turns_rain'][0], self.use(key))
        with mock.patch.object(self.f, 'sky', '小雨'):
            self.assertEqual(HERE['ranch_wool']['lines']['rain'], self.use('ranch_wool'))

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

    def test_no_sheep_ever_stands_in_a_wall_or_a_trough(self):
        rows = [list(r) for r in MAPS[RANCH]['rows']]
        rows[35][10] = '#'  # farm_trough of the stories
        spots = node(f'''
          import flock from {json.dumps((WEB / 'maps/ranch_flock.js').as_uri())}
          const out = new Set(), run = (minutes, wet, row, people, from, to, dt = .7) => {{
            const o = {{}}
            for (let t = from; t < to; t += dt) {{
              const objects = [], list = [], E = {{ t, minutes: minutes(t), wet, o, objects, people, art: {{ rect() {{}} }}, row: id => row(id, t - from),
                view: {{ x: 0, y: 0, w: 1536, h: 1152 }}, wild: (form, u, v) => list.push([Math.round(u), Math.round(v)]) }}
              flock.draw(E); objects.forEach(([, f]) => f()); list.forEach(p => out.add(p.join()))
            }}
          }}
          const none = () => undefined, far = [[-999, -999]]
          run(() => 720, 0, none, far, 0, 900); run(() => 720, 1, none, far, 0, 40, .1)
          for (const [a, b] of [[400, 440], [770, 800], [432, 940], [250, 900]]) run(() => 720, 0, none, [[a, b]], 0, 60, .1)
          run(() => 720, 0, (id, s) => id === 'ranch_bucket' ? {{ ago: s }} : undefined, [[420, 780]], 100, 134, .1)
          run(t => 1015 + t, 0, none, far, 0, 90, .1); run(t => 385 + t, 0, none, far, 0, 90, .1)
          console.log(JSON.stringify([...out].map(p => p.split(',').map(Number))))''')
        self.assertGreater(len(spots), 3000)
        for u, v in spots:
            for du in (-6, 6):
                x, y = int((u+du)//24), int((v-3)//24)
                self.assertIn(rows[y][x], '.,=', ((u, v), (x, y)))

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


class KeptFree(unittest.TestCase):
    def test_everybody_on_the_ranch_keeps_real_boxes_free(self):
        """One list of boxes given as a box (NaN) and every hint and name of that picture loses its way."""
        odd, places = draw(game('ranch', ((3, 3), (3, 3))), '''
          const places=D.view[0].scene.trip.spots.map(q=>[q.id,q.x*24+12,q.y*24+12]), odd=[]
          for(const [id,x,y] of places) { couch([[x-30,y+26],[x+30,y+26]])
            for(const box of L.taken()) if(![4,5].includes(box.length) || !box.slice(0,4).every(Number.isFinite)) odd.push([id,box]) }
          out([odd.slice(0,4),places.map(q=>q[0])])''', every_place)
        self.assertEqual([], odd)
        self.assertIn('ranch_sheep', places)


if __name__ == '__main__':
    unittest.main()
