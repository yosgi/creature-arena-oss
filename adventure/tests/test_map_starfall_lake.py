"""The ground of Starfall Lake: what the story and the people there rely on."""
import json
import re
import subprocess
import unittest
from math import dist
from pathlib import Path

from activities import casting, map_play
from activities.life import HOUR
from activities.map_play import HANDLERS, VIEWS
from activities.skills import OBSTACLES
from field.wild import Field
from rooms.session import Adventure
from stories.lake_data import NET_CELL
from stories.lake_folk import BOBBER, SINKER
from stories.lake_stage import NET
from world import seas
from world.map_detail import footprint
from world.maps import starfall_lake as lake
from world.regions import GATES, LAKE_ISLAND, LAKE_ISLAND_CELLS, LAKE_SHORE, MAPS, PASSABLE, Z, cell, center, clear, route

LAKE = Z('starfall_lake')
ROWS = MAPS[LAKE]['rows']
THINGS = lake.PLAY


def walk(start):
    seen, todo = {start}, [start]
    while todo:
        x, y = todo.pop()
        for q in ((x+1, y), (x-1, y), (x, y+1), (x, y-1)):
            if q not in seen and ROWS[q[1]][q[0]] in PASSABLE:
                seen.add(q)
                todo.append(q)
    return seen


class Ground(unittest.TestCase):
    def setUp(self):
        self.reached = walk((32, 24))

    def test_the_plan_has_the_size_of_the_map(self):
        self.assertEqual(48, len(lake.GROUND_PLAN))
        self.assertEqual({64}, {len(row) for row in lake.GROUND_PLAN})

    def test_open_water_where_the_story_comes_over_the_lake(self):
        for y in range(17, 23):
            self.assertEqual({'~'}, set(ROWS[y][12:20]), y)

    def test_no_ground_turns_into_rock_unseen(self):
        """The terrain makes rock of ground nobody can get to. Here only what the plan closes may be closed, and all
        other ground is joined with the boardwalk (the same check as in the misty woods)."""
        self.assertFalse([(x, y) for y, row in enumerate(ROWS) for x, k in enumerate(row) if k == 'R'])
        isles = {(x+i, y+j) for x, y, w, h in seas.ISLETS['starfall_lake'] for i in range(w) for j in range(h)}
        ground = {(x, y) for y, row in enumerate(ROWS) for x, k in enumerate(row) if k in PASSABLE}
        self.assertEqual(set(), ground-self.reached-LAKE_ISLAND_CELLS-isles)

    def test_every_gate_is_joined_to_the_boardwalk(self):
        for cell in ((4, 24), (32, 5), (59, 24), (32, 41)):
            self.assertIn(cell, self.reached)

    def test_the_island_is_for_partners_only(self):
        self.assertIn(LAKE_SHORE, self.reached)
        self.assertIn(LAKE_ISLAND, LAKE_ISLAND_CELLS)
        self.assertFalse(LAKE_ISLAND_CELLS & self.reached)

    def test_things_to_do_can_be_reached_and_are_not_built_over(self):
        solid = {c for kind, x, y, *_ in lake.PROPS for c in footprint(kind, x, y)}
        for p in THINGS:
            self.assertIn(p['at'], LAKE_ISLAND_CELLS if p['id'] == 'lake_log' else self.reached, p['id'])
            self.assertNotIn(p['at'], solid, p['id'])

    def test_the_water_in_the_east_is_behind_reeds(self):
        # It is not joined with the lake, so nobody may take its shore for a place to swim from.
        wet = {(x, y) for y in range(18, 32) for x in range(56, 64) if ROWS[y][x] == '~'}
        self.assertTrue(wet)
        shore = {(a, b) for x, y in wet for a, b in ((x+1, y), (x-1, y), (x, y+1), (x, y-1))
                 if (a, b) in self.reached and ROWS[b][a] != '+'}
        self.assertLessEqual(len(shore), 2, shore)

    def test_nothing_solid_stands_in_the_water(self):
        for kind, x, y, *_ in lake.PROPS:
            for a, b in footprint(kind, x, y):
                self.assertNotEqual('~', ROWS[b][a], (kind, a, b))


    def test_a_rope_is_drawn_at_every_road_that_can_be_closed(self):
        code = (Path(__file__).resolve().parents[1] / 'web/maps/starfall_lake_life.js').read_text()
        ropes = {tuple(map(int, q)) for q in re.findall(r"\[(\d+), (\d+), \d+, \d+, 'sl_\w+', \d\]", code)}
        gates = {(g['x'], g['y']) for g in MAPS[Z('starfall_lake')]['gates']}
        shut = [p for p in THINGS if 'shut' in p]
        self.assertEqual(3, len(shut))
        self.assertEqual(ropes, {g for p in shut for g in gates if g in p['walls']})

    def test_the_boat_lies_in_the_water_and_its_board_stands_ashore(self):
        (u, v, w, h), = seas.MOORED['starfall_lake']
        for x in (u-w+6, u, u+w-6):
            for y in (v-h+4, v+h-4):
                self.assertEqual('~', ROWS[int(y//24)][int(x//24)], (x, y))
        ferry = next(g for g in MAPS[LAKE]['gates'] if g['ferry'])
        x, y = ferry['post']
        self.assertIn(ROWS[int(y//24)][int(x//24)], '.,')


class ClosedRoads(unittest.TestCase):
    """On foot, on horseback or on the water: from no cell of the map one gets behind a closed road."""

    def closed(self, f, *names):
        f.gate_open = lambda a, b, revealed=None: b not in {Z(n) for n in names}

    def setUp(self):
        game = Adventure()
        game.solo = True
        game.open_picker()
        game.choose(0, [0])
        self.f = game.field
        self.f.players[0].update(region=LAKE, pos=center(32, 24))

    def behind(self, s, walls):
        """Every cell joined with the road beyond the barrier, over land or water, without touching the barrier's
        front. One may step ashore up to two cells away, so water counts together with its banks."""
        gate = next((g['x'], g['y']) for g in MAPS[LAKE]['gates'] if g['to'] == Z(s['shut']))
        front = {c for c in s['walls'] for q in ((c[0]+1, c[1]), (c[0]-1, c[1]), (c[0], c[1]+1), (c[0], c[1]-1))
                 if q not in walls and self.open(q)}
        seen, todo = {gate}, [gate]
        while todo:
            x, y = todo.pop()
            for q in ((x+1, y), (x-1, y), (x, y+1), (x, y-1)):
                if q not in seen and q not in front and self.open(q):
                    seen.add(q)
                    todo.append(q)
        return seen

    @staticmethod
    def open(q):
        return 0 <= q[1] < 48 and 0 <= q[0] < 64 and (ROWS[q[1]][q[0]] in PASSABLE or ROWS[q[1]][q[0]] == '~')

    def test_nobody_gets_round(self):
        for s in THINGS:
            if 'shut' not in s:
                continue
            with self.subTest(s['id']):
                self.closed(self.f, s['shut'])
                walls = self.f.walls(0, LAKE)
                self.assertLessEqual(set(s['walls']), walls)
                self.assertLessEqual(self.behind(s, walls), set(s['walls']))

    def test_a_partner_neither_lands_nor_floats_behind(self):
        ways = [s for s in THINGS if 'shut' in s]
        self.closed(self.f, *(s['shut'] for s in ways))
        shut = {c for s in ways for c in s['walls']}
        self.assertFalse(self.f.dry_land(0, LAKE) & shut)
        for i, j in seas.nodes(LAKE):
            at = seas.node_pos((i, j))
            self.assertNotIn(cell(at), shut)
            self.assertNotIn(self.f.land_spot(0, at), shut)

    def test_whoever_is_behind_steps_out_in_front(self):
        for s in THINGS:
            if 'shut' in s:
                self.closed(self.f, s['shut'])
                for c in s['walls']:
                    self.f.players[0]['pos'] = center(*c)
                    map_play.let_out(self.f)
                    self.assertEqual(s['at'], cell(self.f.players[0]['pos']))


class Cove(unittest.TestCase):
    def test_no_tall_reeds_before_the_posts_with_the_knots(self):
        """Whoever unties the right knot stands at (31, 33) and is seen."""
        rows = {(x, y) for kind, x, y, *_ in lake.PROPS if kind == 'sl_reeds'}
        self.assertFalse(rows & {(x, y) for x in (31, 32) for y in range(32, 36)})
        for at in ((31, 33), (32, 32), (32, 33), (33, 34), (34, 34), (39, 21), (41, 21)):
            self.assertTrue(clear(center(*at), LAKE), at)


class Knock(unittest.TestCase):
    def test_a_door_answers_only_while_its_brother_is_inside(self):
        game = Adventure()
        game.solo = True
        game.open_picker()
        game.choose(0, [0])
        f = game.field
        f.players[0].update(region=LAKE, pos=center(52, 42))
        for key, who in (('lake_halves_blue', BOBBER), ('lake_halves_red', SINKER)):
            for hour in range(24):
                f.life.offset = hour*HOUR+60-f.now
                f.lake_folk.clear()
                doing = f.lake_folk_of(who)['doing']
                f.notices[0] = None
                HANDLERS['halves'](f, 0, map_play.SPOTS[key])
                row = {}
                VIEWS['halves'](f, row, map_play.SPOTS[key])
                text = str(f.notices[0][1])
                self.assertEqual(doing == 'home', 'door' in row, (key, hour))
                self.assertEqual(doing != 'home', '没人应' in text, (key, hour))
                self.assertEqual(doing in ('evening', 'door'), '院子里' in text, (key, hour))
            self.assertEqual('home', f.lake_folk_of(who)['doing'], 'at 23 he is inside')


class Presses(unittest.TestCase):
    def test_the_button_to_cut_is_never_there_without_a_way_to_the_tree(self):
        """Over the bushes north of the hidden ball the button came up, and a press did nothing."""
        for o in (o for o in OBSTACLES if o['z'] == LAKE and o['kind'] == 'cut'):
            f = Field([dict(partner=0), dict(partner=1)], True, seed=3)
            walls, at, near = f.walls(0, LAKE), center(o['x'], o['y']), 0
            for x in range(at[0]-52, at[0]+53, 4):
                for y in range(at[1]-52, at[1]+53, 4):
                    # 38 pixels and half a tile, as web/field/nearby.js offers it; behind the tree nobody comes.
                    if (dist((x, y), at) >= 50 or not clear((x, y), LAKE, walls)
                            or not route([x, y], center(32, 24), LAKE, travel=True, blocked=walls)):
                        continue
                    f.players[0].update(region=LAKE, pos=[x, y])
                    dest, _ = f.skill_target(0, o['id'])
                    near += 1
                    self.assertTrue(dist(dest, (x, y)) <= 2 or route([x, y], dest, LAKE, travel=True, blocked=walls),
                                    (o['id'], cell((x, y)), cell(dest)))
            self.assertGreater(near, 0, o['id'])

    def test_the_ferry_is_boarded_at_the_end_of_its_landing_stage(self):
        """The arrow lay half way along the planks; at their end only fishing was offered."""
        z = Z('windmill_meadow')
        x, y = next((g['x'], g['y']) for g in GATES[LAKE] if g['to'] == z)
        self.assertIn(ROWS[y][x], PASSABLE)
        self.assertNotIn(ROWS[y-1][x], PASSABLE, 'the boat lies right behind it')
        back = next(g for g in GATES[z] if g['to'] == LAKE)
        self.assertEqual((x, y), tuple(back['landing']))
        f = Field([dict(partner=0), dict(partner=1)], False, seed=3)
        for seat in (0, 1):
            pos = f.arrival_place(LAKE, seat, back['landing'])
            self.assertTrue(clear(pos, LAKE, f.walls(seat, LAKE)), (seat, pos))
            self.assertTrue(route(list(pos), center(32, 24), LAKE, travel=True, blocked=f.walls(seat, LAKE)), (seat, pos))

    def test_no_float_lands_in_the_net_of_lapras(self):
        """From both banks of the cove the line went into the net. Freed, the water is open again."""
        f = Field([dict(partner=0), dict(partner=1)], True, seed=3)
        f.wild.clear()
        f.tide_story['active'] = True
        u, v = center(*NET_CELL)

        def on_it():
            """Casts whose float, as it is drawn, touches the net (web/maps/starfall_lake_story.js)."""
            out, casts = set(), 0
            for x in range(NET_CELL[0]-7, NET_CELL[0]+8):
                for y in range(NET_CELL[1]-6, NET_CELL[1]+6):
                    pos = center(x, y)
                    if not clear(pos, LAKE, f.walls(0, LAKE)):
                        continue
                    for face in range(8):
                        f.players[0].update(region=LAKE, pos=list(pos), face=face)
                        spot = casting.landing(f, 0)
                        if spot:
                            casts += 1
                            a, b = casting.drawn(pos, *spot)
                            if abs(a-u) < 31+5 and v-37-4 < b < v+6+8:
                                out.add((x, y))
            return out, casts
        self.assertTrue(f.lake_black())
        caught, casts = on_it()
        self.assertEqual(set(), caught)
        self.assertGreater(casts, 0, 'beside the net one still fishes')
        f.flags[NET] = '1'
        self.assertTrue(on_it()[0], 'the net is gone')

    def test_no_lantern_hangs_in_front_of_a_head_in_the_hut(self):
        """Two of the three hang where one can stand below: those belong behind whoever is there."""
        code = """
const {ROOMS} = await import('./rooms/starfall_lake.js')
const put = [], E = new Proxy({t: 1, since: () => 99, put: (y, draw) => put.push([y, draw]), rect: (x, y) => { E.x = Math.min(E.x, x) }, x: 1e9,
  art: new Proxy({}, {get: () => () => {}})}, {get: (o, k) => k in o ? o[k] : () => {}})
ROOMS['room.reed_hut'].live(E)
const out = []
for (const [y, draw] of put) { E.x = 1e9; try { draw() } catch { continue } if (E.x < 1e9) out.push([y, E.x + 5]) }
console.log(JSON.stringify(out))
"""
        out = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True,
                             cwd=Path(__file__).parents[1]/'web')
        self.assertEqual(0, out.returncode, out.stderr)
        rows, seen = MAPS[Z('room.reed_hut')]['rows'], 0
        for sort, x in json.loads(out.stdout):
            if rows[3][int(x//24)] in PASSABLE:
                seen += 1
                self.assertLess(sort, 3*24, x)
        self.assertEqual(2, seen)


class Looks(unittest.TestCase):
    """Players took the people of the lake for those of the fog woods: the same cap, the same bun."""
    CODE = """
const {lookOf, OUTFIT_LOOKS} = await import('./trainer_art.js')
const seen = (n, k) => { const s = lookOf(n, k ? OUTFIT_LOOKS[k] : null)
  return [s.hat ?? s.bits?.front?.find(b => b.cap)?.rows.join() ?? 'none', s.hair, s.top[1]] }
console.log(JSON.stringify(PEOPLE.map(p => seen(...p))))
"""

    def test_nobody_shares_a_hat_a_hair_colour_or_a_shirt(self):
        from stories import fog_folk, lake_folk
        people = [*lake_folk.LOOKS.values(), *([look] for look in fog_folk.LOOKS.values())]
        code = f'const PEOPLE = {json.dumps(people)}\n{self.CODE}'
        out = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True,
                             cwd=Path(__file__).parents[1]/'web')
        self.assertEqual(0, out.returncode, out.stderr)
        hats, hair, shirts = zip(*json.loads(out.stdout))
        worn = [hat for hat in hats if hat != 'none']
        self.assertEqual(len(set(worn)), len(worn), worn)
        self.assertEqual(len(set(hair)), len(hair), hair)
        self.assertEqual(len(set(shirts)), len(shirts), shirts)


if __name__ == '__main__':
    unittest.main()
