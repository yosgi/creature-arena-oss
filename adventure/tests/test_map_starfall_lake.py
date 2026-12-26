"""The ground of Starfall Lake: what the story and the people there rely on."""
import unittest

from world.map_detail import footprint
from world.maps import starfall_lake as lake
from world.regions import LAKE_ISLAND, LAKE_ISLAND_CELLS, LAKE_SHORE, MAPS, PASSABLE, Z

ROWS = MAPS[Z('starfall_lake')]['rows']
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
            self.assertIn(p['at'], self.reached, p['id'])
            self.assertNotIn(p['at'], solid, p['id'])

    def test_nothing_solid_stands_in_the_water(self):
        for kind, x, y, *_ in lake.PROPS:
            for a, b in footprint(kind, x, y):
                self.assertNotEqual('~', ROWS[b][a], (kind, a, b))


if __name__ == '__main__':
    unittest.main()
