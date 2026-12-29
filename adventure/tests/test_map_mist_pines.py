"""The map of the Mist Pines: everything can be walked to, both closed roads are really closed, the numbers lead up to the
school, and its small things keep what they count."""
import unittest
from collections import deque

from activities import map_play as P
from activities.pines_play import CARE, HEAP, TOP, WATER
from i18n.catalog import translate
from stories import school
from stories.pines_folk import DAY, SHAN, WET
from stories.school import DONE, END, FOREST, NORTH, STAY, TOGETHER
from test_meadow_story import clock, game
from world import map_detail as D
from world.maps import mist_pines as M
from world.places import SPOTS
from world.regions import GATES, MAPS, PASSABLE, center, clear, neighbours

HERE = {k: s for k, s in P.SPOTS.items() if s['z'] == FOREST}
ROWS = MAPS[FOREST]['rows']


def reach(start=(34, 25), shut=()):
    seen, todo = {start}, deque([start])
    while todo:
        for q in neighbours(*todo.popleft()):
            if q not in seen and q not in shut and ROWS[q[1]][q[0]] in PASSABLE:
                seen.add(q)
                todo.append(q)
    return seen


class Layout(unittest.TestCase):
    def test_everything_can_be_walked_to(self):
        seen = reach()
        places = {**{k: (s['x'], s['y']) for k, s in SPOTS.items() if s['z'] == FOREST}, **{k: s['at'] for k, s in HERE.items()},
                  **{g['name']: (g['x'], g['y']) for g in GATES[FOREST]},
                  **{f'{SHAN} {hour}': cell for hour, cell, _ in DAY if cell}, 'wet': WET[0]}
        for name, at in places.items():
            self.assertIn(at, seen, name)

    def test_no_ground_is_cut_off(self):
        self.assertFalse([(x, y) for y, row in enumerate(ROWS) for x, k in enumerate(row) if k == 'R'])

    def test_every_number_has_its_board_and_they_lead_to_the_school(self):
        boards = {k: (x, y) for kind, x, y, k in (p for p in D.PROPS['mist_pines'] if p[0] == 'mp_post')}
        self.assertEqual(set(range(1, 10)), set(boards))
        for n, (x, y) in boards.items():
            self.assertEqual((x, y+1), HERE[f'mp_post{n}']['at'])
        rows = [boards[n][1] for n in range(1, 10)]
        self.assertEqual(rows, sorted(rows, reverse=True))

    def test_the_planted_trees_stand_in_line(self):
        gaps = {(x, y) for x in M.PLANTED[0] for y in M.PLANTED[1] if ROWS[y][x] != 'T'}
        self.assertLessEqual(gaps, M.LANE)

    def test_the_young_tree_saves_a_long_way_and_never_has_to_be_cut(self):
        tree, sides = (55, 40), ((54, 40), (56, 40))
        for q in sides:
            self.assertIn(q, reach(shut={tree}))
        for cut in (False, True):  # an old save that cut it, and one that did not
            f = game()
            state = f.skill_state()
            if cut:
                state['cleared'] = [[[1, f.now]], []]
            f.load_skills(state)
            self.assertEqual(not cut, tree in f.walls(0, FOREST))
            # Whoever was saved where a pine of the row stands now is taken to the signpost.
            f.players[0].update(region=FOREST, pos=list(center(55, 37)))
            f.unstick()
            self.assertTrue(clear(f.players[0]['pos'], FOREST, f.walls(0, FOREST)))

    def test_nobody_wild_beside_the_door(self):
        self.assertTrue(M.quiet(32, 18) and not M.quiet(10, 30))


class Things(unittest.TestCase):
    def setUp(self):
        self.f = game(False)
        clock(self.f, 10)

    def use(self, key, i=0):
        s = HERE[key]
        self.f.stop(i)
        self.f.panel = [None, None]
        self.f.players[i].update(region=FOREST, pos=center(*s['at']))
        self.f.grace[i] = self.f.now+99
        self.f.notices[i] = None
        self.f.play_use(i, key)
        return str(self.f.notices[i])

    def test_counting_from_one_to_nine_is_answered_and_only_then(self):
        for n in range(1, 9):
            self.use(f'mp_post{n}')
        self.assertIn('停住了', self.use('mp_post9'))
        self.assertNotIn('停住了', self.use('mp_post9'))  # out of turn
        for n in (1, 2, 4, 5, 6, 7, 8):
            self.use(f'mp_post{n}')
        self.assertNotIn('停住了', self.use('mp_post9'))
        self.f.flags.update({END: STAY, DONE: '1'})
        for n in range(1, 9):
            self.use(f'mp_post{n}', n % 2)  # both count together
        self.assertIn('十', self.use('mp_post9'))

    def test_the_numbers_are_translated(self):
        words = []
        for n in range(1, 10):
            self.use(f'mp_post{n}', 0)
            words.append(str(translate(self.f.notices[0], 'en')))
        for word, said in zip('One Two Three Four Five Six Seven Eight Nine'.split(), words):
            self.assertIn(word, said)
        self.assertNotRegex(''.join(words), '[\u4e00-\u9fff]')

    def test_a_damaged_count_starts_again(self):
        day = self.f.life.day(self.f.now)
        for bad in ('--5:1', '\u00b2:\u00b2', f'{day}:\u00b2', f'{day}:-4', ':', '', 7, None, [1], {'a': 1}):
            with self.subTest(bad=bad):
                for key in (HEAP, WATER):
                    self.f.flags[key] = bad
                self.use('mp_rake')
                self.f.view(0)
                self.assertEqual(f'{day}:1', self.f.flags[HEAP])

    def test_the_heap_grows_then_one_jumps_in_and_is_swept_tomorrow(self):
        for n in range(TOP):
            self.use('mp_rake')
            self.assertEqual(n+1, int(self.f.flags[HEAP].split(':')[1]))
            self.assertIsNone(self.f.rest[0])
        self.use('mp_rake')
        self.assertEqual('mp_rake', self.f.rest[0]['id'])
        self.use('mp_rake', 1)
        self.assertEqual({0, 1}, {r['seat'] for r in self.f.rest})
        self.f.view(0)
        self.f.play_stand(0), self.f.play_stand(1)
        clock(self.f, 10)
        self.f.life.offset += 24*3600*P.SHOW  # some later day
        self.use('mp_rake')
        self.assertEqual('1', self.f.flags[HEAP].split(':')[1])

    def test_the_young_trees_grow_once_a_day(self):
        self.use('mp_water')
        self.assertIn('喝饱', self.use('mp_water'))
        self.assertEqual('1', self.f.flags[WATER].split(':')[1])
        for n in range(CARE+2):
            self.f.flags[WATER] = f'{-9-n}:{self.f.flags[WATER].split(":")[1]}'
            self.use('mp_water')
        self.assertEqual(str(CARE), self.f.flags[WATER].split(':')[1])

    def test_the_window_tells_of_every_step(self):
        said = set()
        for flags in ({}, {school.START: '1'}, dict.fromkeys((school.START, *school.FOUND), '1'),
                      {**dict.fromkeys((school.START, *school.FOUND), '1'), school.PLAYED: 'A'}, {school.COUNTED: '1'},
                      {END: STAY}, {END: TOGETHER}):
            self.f.flags.update(flags)
            said.add(self.use('mp_listen'))
        self.assertEqual(7, len(said))


class Folk(unittest.TestCase):
    def test_she_goes_through_her_day_unseen_and_home_at_night(self):
        f = game(False)
        for p in f.players:
            p['region'] = school.SCHOOL
        for hour, at, _ in DAY:
            clock(f, hour+.5)
            f.sky = '晴'
            f.tick_pines_folk()
            self.assertEqual(at, f.pines_at()[0])
        clock(f, 10)
        f.sky = '晴'
        f.tick_pines_folk()
        f.players[0].update(region=FOREST, pos=center(13, 16))
        clock(f, 12.5)
        f.tick_pines_folk()
        self.assertEqual((13, 14), f.pines_at()[0])  # not while somebody stands beside her

    def test_she_speaks_of_the_traveller_only_after_the_drawing(self):
        f = game(False)
        self.assertFalse(any('背包' in line for line in f.pines_news()))
        f.flags.update({END: STAY, NORTH: '1'})
        self.assertTrue(any('背包' in line for line in f.pines_news()))

    def test_nobody_stands_in_a_thing(self):
        for _, at, _ in DAY:
            if at:
                self.assertTrue(clear(center(*at), FOREST), at)


if __name__ == '__main__':
    unittest.main()
