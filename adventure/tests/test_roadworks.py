"""Closed roads: the fence stands across the road, and nobody gets behind it from anywhere."""
import unittest
from collections import deque

from world.regions import GATES, HEIGHT, MAPS, OUTDOORS, PASSABLE, REGION_IDS, WIDTH, neighbours

# Here the ground beside the road is open as far as the edge of the map, so only the road is closed.
# Remove a map from this list when its wood, rocks or water close up to the road; never add one.
OPEN_BESIDE = {('mist_pines', (4, 24)), ('evergreen_wood', (4, 24)), ('rocky_shore', (4, 24)), ('moonview_cave', (32, 5)), ('red_rock_valley', (32, 5)),
               ('maple_wood', (59, 24)), ('maple_bridge', (32, 41)), ('maple_bridge', (59, 24))}


def outward(g):
    x, y = g['x'], g['y']
    return min((x, (-1, 0)), (WIDTH-1-x, (1, 0)), (y, (0, -1)), (HEIGHT-1-y, (0, 1)))[1]


def reach(rows, start, walls):
    seen, todo = {start}, deque([start])
    while todo:
        for q in neighbours(*todo.popleft()):
            if q not in seen and q not in walls and rows[q[1]][q[0]] in PASSABLE:
                seen.add(q)
                todo.append(q)
    return seen


def closed():
    for z in range(OUTDOORS):
        for g in GATES[z]:
            if 'fence' in g:
                yield z, g


class ClosedRoads(unittest.TestCase):
    def test_the_fence_stands_across_the_road_over_its_whole_width(self):
        for z, g in closed():
            dx, dy = outward(g)
            rows, line = MAPS[z]['rows'], [tuple(q) for q in g['fence']]
            with self.subTest(REGION_IDS[z], at=(g['x'], g['y'])):
                self.assertIn((g['x'], g['y']), line)
                self.assertEqual(len({x if dx else y for x, y in line}), 1)
                doors = [(o['x'], o['y']) for o in GATES[z] if o is not g]
                near = {(a+i, b+j) for a, b in doors for i in (-1, 0, 1) for j in (-1, 0, 1)}
                self.assertFalse(near & set(line))  # nobody is shut out of a house at the road
                for (x, y), step in ((line[0], -1), (line[-1], 1)):
                    q = x+abs(dy)*step, y+abs(dx)*step
                    self.assertTrue(q in near or rows[q[1]][q[0]] not in '=+', q)

    def test_from_no_cell_one_can_walk_round_it(self):
        found = set()
        for z, g in closed():
            dx, dy = outward(g)
            walls = {tuple(q) for q in g['fence']}
            behind = reach(MAPS[z]['rows'], (g['x']+dx, g['y']+dy), walls)
            # Every cell of the map from which that ground can be reached: only the road beyond it.
            if any((x-g['x'])*dx+(y-g['y'])*dy < 0 for x, y in behind):
                found.add((REGION_IDS[z], (g['x'], g['y'])))
        self.assertEqual(found, OPEN_BESIDE)

    def test_both_closed_roads_of_the_misty_woods_are_shut(self):
        self.assertEqual({(g['x'], g['y']) for z, g in closed() if REGION_IDS[z] == 'fog_woods'}, {(59, 24), (48, 5)})
        self.assertNotIn('fog_woods', {name for name, _ in OPEN_BESIDE})


if __name__ == '__main__':
    unittest.main()
