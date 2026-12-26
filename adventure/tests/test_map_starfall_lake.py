"""The ground of Starfall Lake: what the story and the people there rely on."""
import re
import unittest
from pathlib import Path

from activities import map_play
from activities.life import HOUR
from activities.map_play import HANDLERS, VIEWS
from rooms.session import Adventure
from stories.lake_folk import BOBBER, SINKER
from world import seas
from world.map_detail import footprint
from world.maps import starfall_lake as lake
from world.regions import LAKE_ISLAND, LAKE_ISLAND_CELLS, LAKE_SHORE, MAPS, PASSABLE, Z, cell, center, clear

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


if __name__ == '__main__':
    unittest.main()
