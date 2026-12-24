"""Tide Town: the drawing and the ground agree, the things to do there work for one and for two,
and what they paint or throw is told to the client.
"""
import unittest

from activities import map_play, tide_play
from activities.life import HOUR
from activities.map_play import SPOTS as PLAY
from test_map_detail import Playing as Base
from world import map_detail, seas
from world.maps import tide_town as town
from world.places import SPOTS
from world.regions import GATES, MAPS, PASSABLE, TOWN, center, clear, route

ROWS = MAPS[TOWN]['rows']


class Ground(unittest.TestCase):
    def test_drawing_has_the_size_of_a_map_and_known_letters(self):
        self.assertEqual({64}, {len(r) for r in town.GROUND_PLAN})
        self.assertEqual(48, len(town.GROUND_PLAN))
        self.assertLessEqual(set(''.join(town.GROUND_PLAN)), set(town.LAND) | set('.,~+TR'))

    def test_walls_cliffs_and_the_channel_hold_and_streets_are_open(self):
        taken = {c for kind, x, y, *_ in town.PROPS for c in town.footprint(kind, x, y)}
        taken |= {(x+n, y) for x, y, count in town.FENCES for n in range(count)}
        for y, line in enumerate(town.GROUND_PLAN):
            for x, letter in enumerate(line):
                if letter in 'WKgvV':
                    self.assertEqual('#', ROWS[y][x], (x, y))
                elif letter in 'cdqtpSB' and (x, y) not in taken and ROWS[y][x] != '#':
                    self.assertIn(ROWS[y][x], PASSABLE, (x, y))

    def test_mounts_swim_around_moored_boats(self):
        for u, v, w, h in seas.MOORED['tide_town']:
            self.assertFalse(seas.floats(TOWN, (u, v)))
            self.assertTrue(seas.floats(TOWN, (u, v+h+2)), (u, v))

    def test_every_door_and_exit_can_be_walked_to_from_the_square(self):
        for g in GATES[TOWN]:
            self.assertTrue(route(center(32, 24), center(g['x'], g['y']), TOWN, travel=True), g['name'])

    def test_nothing_stands_between_ampharos_and_the_sea(self):
        s = SPOTS['lamplight']
        below = [ROWS[y][s['x']] for y in range(s['y']+1, 46)]
        self.assertNotIn('T', below)
        self.assertNotIn('F', below)
        self.assertIn('~', below)
        solid = {c for kind, x, y, *_ in town.PROPS for c in map_detail.footprint(kind, x, y)}
        self.assertFalse([c for c in solid if c[1] > s['y'] and abs(c[0]-s['x']) < 4 and c[1] < 41])
        for dx in (-2, -1, 1, 2):  # room for two on either side
            self.assertTrue(clear(center(s['x']+dx, s['y']), TOWN), dx)

    def test_the_lighthouse_stands_close_to_ampharos(self):
        door = next(g for g in GATES[TOWN] if g['name'] == '旧灯塔')
        way = route(center(SPOTS['lamplight']['x']-1, SPOTS['lamplight']['y']), center(door['x'], door['y']), TOWN, travel=True)
        self.assertLessEqual(len(way), 9)


class Together(Base):
    """Two players; `Alone` runs the same with the companion."""

    def row(self, key):
        return next(r for r in self.f.view(0)['play'] if r['id'] == key)

    def wait(self, seconds):
        for _ in range(int(seconds/.05)):
            self.f.tick(.05)

    def test_paper_boats_race_and_both_hear_the_result(self):
        f = self.f
        self.go('tide_float', 1)
        self.use('tide_float', 0)
        if not self.solo:
            self.use('tide_float', 1)
        self.assertEqual({0, 1}, {q[0] for q in self.row('tide_float')['boats']})
        self.use('tide_float', 0)
        self.assertIn('还在路上', f.notices[0][1])
        self.wait(tide_play.FLOAT_TIME+tide_play.FLOAT_LUCK+1)
        self.assertEqual([], self.row('tide_float')['boats'])
        self.assertRegex(f.notices[0][1], '先到|慢了|没输')

    def test_every_outcome_of_the_race_is_told(self):
        for mine, theirs, words in ((9, 11, '先到'), (11, 9, '慢了'), (10, 10.1, '没输'), (10.1, 10, '没输')):
            f = self.f
            self.go('tide_float', 1)
            f.notice(0, '')
            f.toys['tide_float'] = [dict(who=0, at=f.now, time=mine), dict(who=1, at=f.now, time=theirs)]
            self.wait(12)
            self.assertIn(words, f.notices[0][1], (mine, theirs))

    def test_a_boat_without_a_rival_simply_arrives(self):
        f = self.f
        f.players[1]['region'] = 0
        self.use('tide_float', 0)
        self.assertEqual(1, len(self.row('tide_float')['boats']))
        self.wait(tide_play.FLOAT_TIME+tide_play.FLOAT_LUCK+1)
        self.assertIn('漂进海里', f.notices[0][1])

    def test_leaving_while_the_boat_floats_says_nothing_elsewhere(self):
        f = self.f
        self.use('tide_float', 0)
        for p in f.players:
            p['region'] = 0
        before = f.notices[0][:]
        self.wait(tide_play.FLOAT_TIME+tide_play.FLOAT_LUCK+1)
        self.assertNotIn('海里', f.notices[0][1])
        self.assertEqual([], f.toys['tide_float'], before)

    def test_the_boat_is_painted_by_both_and_launched_the_next_day(self):
        f = self.f
        bare = tide_play.code('')
        self.assertEqual(3**tide_play.BOARDS-1, bare)
        self.assertEqual(bare, self.row('tide_paint')['n'] if f.players[0]['region'] == TOWN else bare)
        self.go('tide_paint', 1)
        while len(tide_play.coats(f)[0]) < tide_play.BOARDS:
            self.use('tide_paint', 0 if self.solo else len(tide_play.coats(f)[0]) % 2)
        row = self.row('tide_paint')
        self.assertNotIn('fleet', row)
        self.assertLess(row['n'], bare)
        done, _ = tide_play.coats(f)
        self.assertEqual({'0', '1'}, set(done))
        self.use('tide_paint', 0)
        self.assertIn('漆还没干', f.notices[0][1])
        f.life.offset += 24*HOUR
        row = self.row('tide_paint')
        self.assertEqual((bare, tide_play.code(done)), (row['n'], row['fleet']))
        self.use('tide_paint', 0)  # the next one, and the first stays in the water
        self.assertEqual(tide_play.code(done), self.row('tide_paint')['fleet'])

    def test_junk_in_the_save_is_an_unpainted_boat(self):
        for junk in (None, 7, 'x', '3:abc', ':', '99:010101010101'):
            self.f.flags['tide_paint'] = junk
            self.go('tide_paint')
            self.assertGreaterEqual(self.row('tide_paint')['n'], 0)

    def test_the_crab_pot_slips_back_and_two_are_faster(self):
        f = self.f
        f.players[1]['region'] = 0
        self.use('tide_pot', 0)
        self.assertEqual(1, self.row('tide_pot')['n'])
        self.wait(4)
        self.assertEqual(0, self.row('tide_pot')['n'])
        alone = 0
        while 'got' not in self.row('tide_pot'):
            self.use('tide_pot', 0)
            alone += 1
        self.assertEqual(tide_play.PULLS, alone)
        self.wait(tide_play.SHOW+1)
        self.go('tide_pot', 1)
        both = 0
        while 'got' not in self.row('tide_pot'):
            self.use('tide_pot', 0 if self.solo else both % 2)
            both += 1
        self.assertLess(both, alone)
        self.assertEqual(tide_play.CATCH[self.row('tide_pot')['got']], f.notices[0][1])

    def test_stones_are_counted_and_the_best_of_the_day_is_kept(self):
        f = self.f
        best = 0
        for _ in range(12):
            self.use('tide_skip', 0)
            who, ago, hops = self.row('tide_skip')['stones'][-1]
            self.assertEqual(0, who)
            best = max(best, hops if hops > 1 else 0)
            self.assertEqual(best, f.toys['tide_skip']['best'])
            self.use('tide_skip', 0)
            self.assertIn('先数着', f.notices[0][1])
            self.wait(tide_play.SKIP_TIME+.1)
        f.life.offset += 24*HOUR
        self.use('tide_skip', 0)
        self.assertLessEqual(f.toys['tide_skip']['best'], 9)
        self.assertEqual(f.life.day(f.now), f.toys['tide_skip']['day'])

    def test_the_scale_knows_heavy_from_light(self):
        f = self.f
        for form, size in (('snorlax', 2), ('pikachu', 0), ('bulbasaur', 1)):
            f.players[0]['lead'] = form
            self.use('tide_scale', 0)
            self.assertEqual(size, self.row('tide_scale')['n'], form)

    def test_two_sit_on_the_see_saw_and_behind_the_board(self):
        for key in ('tide_saw', 'tide_board', 'tide_seat', 'tide_table'):
            self.assertEqual(2, len(PLAY[key]['seats']), key)
        f = self.f
        self.go('tide_saw', 1)
        self.use('tide_saw', 0)
        if not self.solo:
            self.use('tide_saw', 1)
        self.assertEqual({'tide_saw'}, {r['id'] for r in f.rest})
        self.assertEqual({0, 1}, {r['seat'] for r in f.rest})

    def test_every_kind_of_thing_here_has_somebody_who_handles_it(self):
        known = {'seat', 'look', 'build', 'ring', 'feed', 'treat'} | set(map_play.HANDLERS)
        self.assertLessEqual({p['do'] for p in town.PLAY}, known)


class Alone(Together):
    solo = True


# The shared cases of the base class run in test_map_detail.
for _name in [n for n in dir(Base) if n.startswith('test_')]:
    setattr(Together, _name, None)


del Base

if __name__ == '__main__':
    unittest.main()
