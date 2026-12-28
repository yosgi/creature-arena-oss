"""What appears on the ground of Shipwreck Bay (stories/bay_ground.py) shuts nobody in and nobody walks through
it: every stage, every cell, everybody's whole day."""
from itertools import product
from math import dist

import test_bay_folk
from activities.mount_rules import MOOR_TIME
from stories.bay_data import BAY, BUILT, DAY, GYARADOS, HOLD, HOME, HOMECOMING, MET, SAVABLE, SAVED, SENT, SITES, SLEPT, WITHIN
from stories.bay_ground import THINGS, cells_of
from stories.homes_data import BAY_ROOMS
from test_bay_story import BayStoryTest
from test_mounts import run
from test_steeds import off, steed, up
from world.regions import MAPS, PASSABLE, TOWN, cell, center, clear, neighbours, sign_landing

LAND = {(x, y) for y, row in enumerate(MAPS[BAY]['rows']) for x, k in enumerate(row) if k in PASSABLE}


def reach(walls=frozenset()):
    seen, todo = {sign_landing(BAY)}, [sign_landing(BAY)]
    while todo:
        for c in neighbours(*todo.pop()):
            if c in LAND and c not in walls and c not in seen:
                seen.add(c)
                todo.append(c)
    return seen


class GroundTest(BayStoryTest):
    stage = test_bay_folk.FolkTest.stage

    def stages(self):
        """Every stage of the story and the days after, with every choice of saved houses."""
        f = self.f
        for flags in ({}, {MET: 'x'}, {MET: 'x', SITES[0]: 'x'}, {MET: 'x', SITES[0]: 'x', SITES[1]: 'x'},
                      {MET: 'x', **dict.fromkeys(SITES, 'x')}, {MET: 'x', **dict.fromkeys(SITES, 'x'), GYARADOS: 'x'}):
            f.flags.clear()
            f.flags.update(flags)
            f.flags.update({DAY: str(f.life.day(f.now))} if GYARADOS in flags else {})
            f.bay_houses = f.bay_things = None
            yield 'story', len(flags)
        for days, kept in product(range(6), product(('', 'saved', 'whole'), repeat=len(SAVABLE))):
            f.flags.clear()
            f.flags.update({SAVED+str(n): how for n, how in zip(SAVABLE, kept) if how})
            self.stage(days)
            f.bay_things = None
            yield days, kept

    def test_every_cell_keeps_a_way_out_at_every_stage(self):
        free, shore, seen = reach(), {(x, y) for x, y in THINGS['pier'][0]}, set()
        for name in self.stages():
            due = frozenset(self.f.bay_due())
            if due in seen:
                continue
            seen.add(due)
            walls = cells_of(due)
            self.assertEqual(set(), free-walls-shore-reach(walls), (name, sorted(due)))
        self.assertGreater(len(seen), 8)

    def test_whoever_stands_there_is_moved_and_walks_on(self):
        """Every cell of everything, just before it appears."""
        for name, (cells, _) in THINGS.items():
            if name in ('pier', 'fire'):
                continue
            days = next(d for d in range(1, 6) if self.stage(d) and name in self.f.bay_due())
            for at in cells:
                f = self.stage(days)
                if name not in f.bay_due():
                    continue
                f.bay_things = f.bay_due()-{name}
                self.put(0, *at)
                self.put(1, *at)
                self.run_for(1)
                self.assertIn(name, f.bay_things, at)
                for i in (0, 1):
                    q = f.players[i]['pos']
                    self.assertNotIn(cell(q), cells_of(f.bay_things), (name, at))
                    self.assertLessEqual(dist(q, center(*at)), 72, (name, at))
                far = list(f.players[0]['pos'])
                best = 0
                for way in ([0, -1], [-1, 0], [1, 0], [0, 1]):
                    for _ in range(12):
                        f.act(0, 'axis', way)
                        f.tick(.05)
                        best = max(best, dist(far, f.players[0]['pos']))
                self.assertGreater(best, 20, (name, at))

    def works(self):
        """The village has got one step further, and somebody comes back to the very place."""
        self.f.flags[BUILT] = str(int(self.f.flags[BUILT])+1)
        self.f.bay_houses = None

    def test_the_long_table_is_laid_beside_whoever_stands_there(self):
        for at in THINGS['table'][0]:
            f = self.stage(4, 23.9)
            self.put(0, *at)
            self.run_for(.2)
            self.assertNotIn('table', f.bay_things)
            self.works()
            self.run_for(1)
            self.assertIn('table', f.bay_things)
            self.assertIn(cell(f.players[0]['pos']), reach(f.bay_walls(BAY)))

    def ridden(self, at, days, *seats):
        """Real mounts on this cell, just before midnight of that day; the driver first."""
        self.setUp()  # a new game each time: only one of them has this partner
        f = self.stage(days, 23.9)
        f.flags[SENT] = 'x'
        for i in (0, 1):
            f.grace[i] = f.now+9999
            f.seen[i][HOMECOMING] = 1
            self.put(i, 55, 33+i)
        steed(f, seats[0])
        up(f, seats[0])
        if len(seats) > 1:
            f.act(seats[1], 'interact', {'ride': 'join'})
            run(f, 1.6)
            self.assertEqual(1, f.players[seats[1]]['ride']['seat'])
        for i in seats:
            f.players[i]['pos'] = center(*at)
            f.players[i]['ride'].update(at=center(*at), v=0)
        self.run_for(.2)
        return f

    def midnight(self):
        self.f.life.offset += test_bay_folk.life_hour()*.2
        self.works()
        self.run_for(1)

    def farthest(self, i):
        f, best = self.f, 0
        place = lambda: (f.players[i].get('ride') or {}).get('at') or f.players[i]['pos']
        start = list(place())
        for way in ([0, -1], [-1, 0], [1, 0], [0, 1]):
            for _ in range(20):
                f.act(i, 'axis', way)
                f.tick(.05)
                best = max(best, dist(start, place()))
        f.act(i, 'axis', [0, 0])
        return best

    def test_it_waits_for_a_mount_and_whoever_sits_on_it(self):
        """Found in the second review: a table laid under a horse held it, and its riders, for good."""
        for name, days, at, seats in (('table', 4, (58, 37), (0,)), ('table', 4, (57, 37), (1, 0)), ('table', 4, (59, 37), (0, 1)),
                                      ('trestle0', 2, (48, 29), (0,)), ('timber3', 0, (44, 37), (1,))):
            f = self.ridden(at, days, *seats)
            self.midnight()
            self.assertIn(name, f.bay_due())
            self.assertNotIn(name, f.bay_things, at)
            self.assertGreater(self.farthest(seats[0]), 40, (name, at))
            f.act(seats[0], 'move', [int(v) for v in center(54, 33)])
            self.run_for(5)
            self.assertIn(name, f.bay_things, at)

    def test_getting_off_there_and_the_mount_that_waits_there(self):
        f = self.ridden((58, 37), 4, 0)
        f.act(0, 'interact', {'ride': 'off'})
        self.midnight()
        run(f, 1.4)
        self.assertFalse(f.players[0].get('ride'))
        self.assertNotIn('table', f.bay_things)
        self.assertGreater(self.farthest(0), 40)
        self.put(0, 55, 33)
        self.run_for(MOOR_TIME+2)
        self.assertIn('table', f.bay_things)

    def test_it_waits_for_a_battle_and_the_view_agrees(self):
        f = self.stage(5)
        f.bay_things = f.bay_due()-{'table'}
        self.put(0, 58, 37)
        f.fights[0] = object()
        f.tick_bay_ground()
        self.assertNotIn('table', f.bay_view(0, BAY)['bay']['things'])
        self.assertEqual((), tuple(f.bay_walls(BAY)))
        f.fights[0] = None
        self.run_for(1)
        self.assertIn('table', f.bay_view(0, BAY)['bay']['things'])
        self.assertIn((58, 37), f.bay_view(0, BAY)['bay']['walls'])

    def test_a_tap_leads_around_it_at_once(self):
        f = self.stage(5)
        f.bay_things = f.bay_due()-{'table'}
        self.put(0, 58, 36)
        f.act(0, 'move', [int(v) for v in center(58, 38)])
        self.run_for(.1)
        for _ in range(200):
            f.tick(.05)
            self.assertTrue(clear(f.players[0]['pos'], BAY, f.bay_walls(BAY)), f.players[0]['pos'])
        self.assertEqual((58, 38), cell(f.players[0]['pos']))

    def test_wild_creatures_step_aside_too(self):
        f = self.stage(5)
        f.bay_things = f.bay_due()-{'table'}
        m = f.spawn(BAY, center(58, 37), 'krabby')
        self.assertIsInstance(m, dict)
        f.tick_bay_ground()
        self.assertNotIn(cell(m['pos']), THINGS['table'][0])
        self.assertIn((58, 37), f.wild_walls(BAY))

    def test_nobody_walks_through_anything_all_day(self):
        """Every hour of every day, midnight included, and each time the sky changes."""
        for days, sky in (*((d, '晴') for d in range(6)), (5, '小雨')):
            f = self.stage(days, 0.5, sky)
            self.run_for(.1)
            everybody = [*f.bay_folk, *f.bay_pair.values()]
            for hour in range(24):
                f.life.offset += test_bay_folk.life_hour()
                for _ in range(400):
                    f.now += .1
                    f.tick_bay_ground()
                    f.tick_bay_folk(.1)
                    walls = f.bay_walls(BAY)
                    for who in everybody:
                        self.assertTrue(clear(who.pos, BAY, walls), (days, hour, who.n, cell(who.pos)))
                    if not any(who.waypoints for who in everybody):
                        break
                for who in everybody:
                    if who.load or who.fetch or f.bay_state(who.n) in ('tent', 'frame') if who in f.bay_folk else False:
                        continue  # to and fro between the wreck and the hut
                    self.assertEqual(list(center(*who.goal)), list(who.pos), (days, hour, who.n, who.part))
                self.assertEqual(f.bay_due(), f.bay_things, (days, hour))

    def test_the_story_stages_keep_everybody_off_the_fire_and_the_pier(self):
        self.put(0, 46, 32)
        self.put(1, 41, 31)
        self.run_for(9)
        f = self.f
        self.assertIn('fire', f.bay_things)
        self.assertIn(cell(f.players[0]['pos']), reach(f.bay_walls(BAY)))


class LeavingTest(BayStoryTest):
    """Who has left the bay (WITHIN in bay_data.py)."""
    stage = test_bay_folk.FolkTest.stage

    def go(self, z, *at):
        for i in (0, 1):
            self.put(i, *(at or (5, 6)), z=z)
        self.run_for(.3)

    def test_every_room_of_the_bay_belongs_to_it(self):
        self.assertLessEqual({BAY, HOLD, *BAY_ROOMS}, WITHIN)
        self.assertNotIn(TOWN, WITHIN)

    def test_a_room_of_the_bay_is_not_another_map(self):
        for z in sorted(WITHIN-{BAY}):
            f = self.stage(0)
            f.flags.pop(HOME, None)
            f.flags[SAVED+'1'] = 'saved'
            f.bay_houses = None
            before = f.bay_target()
            self.run_for(.2)
            self.go(z)
            self.go(BAY, 46, 30)
            self.assertNotIn(HOME, f.flags, z)
            self.assertEqual(before, f.bay_target())
            self.assertFalse(f.bay_back(0))

    def test_another_map_is(self):
        f = self.stage(0)
        self.go(TOWN, 32, 30)
        self.go(BAY, 46, 30)
        self.assertIn(HOME, f.flags)
        self.assertEqual({'out'}, set(f.bay_target()))  # a moment away mends nothing
        self.assertTrue(f.bay_back(0))

    def test_a_night_in_a_room_brings_it_to_the_pier_and_a_tent(self):
        f = self.stage(0, 20)
        f.flags[SAVED+'1'] = 'saved'
        f.bay_houses = None
        self.go(BAY, 46, 30)
        self.go(BAY_ROOMS[1])
        f.life.offset += test_bay_folk.life_hour()*12
        self.go(BAY_ROOMS[1])
        self.go(BAY, 52, 30)
        self.assertIn(HOME, f.flags)
        self.assertIn(SLEPT, f.flags)
        self.assertEqual(1, f.bay_days())
        self.assertEqual({'tent', 'saved', 'out'}, set(f.bay_target()))
        self.assertNotIn('屋顶全', f.bay_man(0)[0][1])
        self.assertIn('睡醒', str(f.bay_panel(0, 'bay_homecoming', 1)))
        self.go(TOWN, 32, 30)
        self.go(BAY, 46, 30)
        self.assertNotIn('fixed', f.bay_target())
        self.assertNotIn(SLEPT, f.flags)

    def test_a_sunrise_in_a_room_is_no_night(self):
        f = self.stage(0, 5.9)
        f.flags.pop(HOME, None)
        self.go(BAY, 46, 30)
        self.go(HOLD)
        self.run_for(20)
        self.assertGreater(f.life.hour(f.now), 6)
        self.go(BAY, 46, 30)
        self.assertNotIn(HOME, f.flags)

    def test_the_way_into_the_hold_is_no_farewell(self):
        f = self.stage(0)
        f.flags.pop(SENT)
        for at in ((40, 33), (38, 37), (37, 36), (38, 32), (35, 32), (33, 31)):
            self.put(0, *at)
            self.put(1, 42, 33)
            self.run_for(.2)
            self.assertNotIn(SENT, f.flags, at)
        self.put(0, 34, 27)
        self.run_for(.2)
        self.assertIn(SENT, f.flags)
