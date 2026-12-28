"""The houses of Maple Bridge and the huts of the fishing village (stories/homes.py)."""
import unittest
from collections import deque

from stories.bay_data import DAY, GYARADOS
from stories.homes_data import (BAY_ROOMS, GROWN, HOSTS, LAMP, LANTERNS, LIT, PRINTS, SEEDLING, SKY,
                                THINGS, TOGETHER)
from test_maple_town import Town
from world.furniture import FURNITURE
from world.places import SPOTS
from world.regions import GATES, ROOM_TABLE, Z, center, clear, neighbours

HOUSE_ROW = {row[0]: n for n, row in enumerate(ROOM_TABLE)}
HOUSES = [row[0] for row in ROOM_TABLE if row[0] in {h[0] for h in HOSTS.values()}
          and not row[0].startswith('room.sprout')]


class Homes(Town):
    def use(self, i, key, wait=.6):
        s = SPOTS[key]
        self.f.players[i].update(region=s['z'], pos=center(s['x'], s['y']), moving=False)
        self.f.homes_touch(i, key)
        self.run_for(wait)

    def test_every_house_is_lived_in_and_has_something_to_do(self):
        self.assertEqual(16, len(HOUSES))
        for room in HOUSES:
            self.assertTrue([k for k, t in THINGS.items() if t[0] == room], room)
            self.assertGreaterEqual(len(FURNITURE[HOUSE_ROW[room]]), 4, room)
        self.assertEqual(set(TOGETHER) - set(THINGS), set())

    def test_nothing_in_a_house_is_out_of_reach(self):
        for room in HOUSES:
            z = Z(room)
            start = GATES[z][0]
            seen = {(start['x'], start['y']-1)}
            todo = deque(seen)
            while todo:
                for n in neighbours(*todo.popleft()):
                    if n not in seen and clear(center(*n), z):
                        seen.add(n)
                        todo.append(n)
            wanted = [(s['x'], s['y']) for s in SPOTS.values() if s['z'] == z]
            self.assertFalse([q for q in wanted if q not in seen], room)

    def test_town_doors_lead_in_and_out(self):
        town = Z('maple_bridge')
        for gate in GATES[town]:
            if gate['kind'] != 'door':
                continue
            self.f.cross(0, gate)
            self.assertEqual(gate['to'], self.f.players[0]['region'])
            self.assertTrue(clear(self.f.players[0]['pos'], gate['to']))
            self.f.cross(0, GATES[gate['to']][0])
            self.assertEqual(town, self.f.players[0]['region'])
            self.assertTrue(clear(self.f.players[0]['pos'], town))

    def test_huts_open_once_they_are_repaired(self):
        f = self.f
        doors = [g for g in GATES[Z('shipwreck_bay')] if g['to'] in BAY_ROOMS]
        self.assertEqual(5, len(doors))
        self.assertTrue(all(f.homes_shut(g) for g in doors))
        f.notices[0] = None
        self.assertTrue(f.homes_bars(0, doors[0]))
        self.assertTrue(f.notices[0])
        f.flags[GYARADOS] = '1'
        f.flags.pop(DAY, None)  # solved under the older story: all repaired
        f.bay_houses = None
        self.assertFalse(any(f.homes_shut(g) for g in doors))
        self.assertFalse(f.homes_bars(0, doors[0]))

    def test_a_present_comes_once_and_for_both(self):
        f = self.f
        before = [dict(p.get('bag', {})) for p in f.players]
        given = []
        f.homes_give = lambda i, who, item: given.append((tuple(f.team(i)), item))
        self.use(0, 'home_tea')
        self.use(1, 'home_tea')
        self.use(0, 'home_tea')
        self.assertEqual([((0, 1), 'bread')], [(tuple(sorted(t)), item) for t, item in given])
        self.assertEqual(before, [dict(p.get('bag', {})) for p in f.players])

    def test_the_partner_keeps_off_the_host_while_the_present_is_shown(self):
        """It walked onto the uncle in the sail hut and hid him behind the words he said."""
        f = self.f
        for key in HOSTS:
            if SPOTS[key].get('hidden'):
                continue
            with self.subTest(key):
                f.panel, f.homes_says = [None, None], {}
                s = SPOTS[key]
                self.use(0, key)
                f.players[0]['pos'] = center(s['x'], s['y']+1)
                self.assertIn(key, f.homes_says)
                self.assertEqual(center(s['x'], s['y']), f.attention(0))
                self.assertIsNone(f.homes_attends(1))
                f.panel = [None, None]
                f.now += 60
                self.assertIsNone(f.homes_attends(0))

    def test_things_that_grow_are_finished_together_and_once(self):
        f = self.f
        given = []
        f.homes_give = lambda i, who, item: given.append(item)
        for key, flag, last in (('home_seedling', SEEDLING, GROWN), ('home_light', LANTERNS, LIT),
                                ('home_scope', SKY, 3)):
            for n in range(last+3):
                self.use(n % 2, key)
                self.assertEqual(min(n+1, last), f.homes_count(flag))
        self.assertEqual(3, len(given))
        view = f.homes_view(Z('room.maple_florist'))
        self.assertEqual((GROWN, LIT), (view['seedling'], view['lanterns']))

    def test_two_people_at_once_get_their_own_line(self):
        f = self.f
        self.use(0, 'home_pour')
        self.assertNotEqual(TOGETHER['home_pour'], f.homes_says['home_pour'][1])
        self.use(1, 'home_pour')
        self.assertEqual(TOGETHER['home_pour'], f.homes_says['home_pour'][1])

    def test_each_leaves_a_handprint(self):
        f = self.f
        self.use(1, 'home_print')
        self.assertEqual([0, 1], f.homes_view(Z('room.bay_east'))['prints'])
        self.use(0, 'home_print')
        self.assertTrue(all(k in f.flags for k in PRINTS))
        self.use(0, 'home_lamp')
        self.assertIn(LAMP, f.flags)


if __name__ == '__main__':
    unittest.main()
