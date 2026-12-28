import unittest

from activities.fishing import TABLE as FISHING
from activities.gym_puzzles import OPEN
from activities.life import HOUR, PASSAGES, PEOPLE, PIERS
from field.wild import Field
from reading import read_all
from world.gym_plans import PLANS
from world.places import GYM_STAFF
from world.regions import (
    FURNITURE, HOME, MAPS, OUTDOORS, REGION_IDS, REGION_INDEX, ROOM_POS, UPSTAIRS, center,
    clear, neighbours, route,
)
from world.rooms import words


class TownTest(unittest.TestCase):
    def setUp(self):
        self.f = Field([dict(partner=0), dict(partner=1)], False, seed=42)
        self.a, self.b = self.f.players
        self.a['pos'] = HOME.copy()
        self.life = self.f.life

    def use(self, value, i=0):
        self.f.act(i, 'interact', value)
        for _ in range(300):
            if not self.f.walk_to[i]:
                break
            self.f.tick(.075)
        self.assertIsNone(self.f.walk_to[i], value)

    def test_touched_furniture_is_told_to_both(self):
        z = REGION_IDS.index('room.bakery')
        for p in (self.a, self.b):
            p.update(region=z, pos=center(5, 7))
        self.use(dict(prop=5))
        self.use(dict(prop=5), 1)
        for i in (0, 1):
            (piece, count, age), = self.f.view(i)['touched']
            self.assertEqual((5, 2), (piece, count))
            self.assertLess(age, 1)
        self.a.update(region=REGION_IDS.index('room.lighthouse'))
        self.assertEqual([], self.f.view(0)['touched'])

    def test_homes(self):
        # Exercise furniture after clearing the mandatory matches on the route.
        self.f.seen[0].update({key: '胜利' for key in GYM_STAFF})
        # With the puzzles solved every piece of furniture can be reached.
        self.f.flags.update({OPEN+plan['leader']: 'x' for plan in PLANS.values()})
        # the door of the last classroom in the old school is open
        self.f.flags.update(school='1', school_end='stay')
        layouts = set()
        for i, props in enumerate(FURNITURE):
            z = i+OUTDOORS
            layouts.add(tuple(MAPS[z]['rows']))
            door = MAPS[z]['gates'][0]
            self.a.update(region=z, pos=center(door['x'], door['y']-1))
            for j, (name, x, y, w, h, note) in enumerate(props):
                self.assertFalse(clear(center(x, y), z))
                self.use(dict(prop=j))
                # The clock runs on meanwhile: some pieces say something else in rain, in mist or at night.
                now = words(REGION_IDS[z], j, note, self.f.sky, self.life.night(self.f.now))
                self.assertIn(now, self.f.view(0)['notice'][1])
            self.use('inspect')
            x, y = MAPS[z]['inspect']
            self.assertEqual(self.a['pos'], center(x, y+1))
            self.use(0)
            # upstairs at Sprout Biotech: the stairs lead to the lobby
            if REGION_IDS[z] in UPSTAIRS:
                self.assertEqual(REGION_INDEX[UPSTAIRS[REGION_IDS[z]][0]], self.a['region'])
                continue
            self.assertLess(self.a['region'], OUTDOORS)
        self.assertEqual(len(layouts), len(FURNITURE))

    def test_residents(self):
        for night in (False, True):
            self.f.solo = True
            self.f.act(0, "rest", 20 if night else 8)
            for n, (name, _, inside, outside, day, late) in enumerate(PEOPLE):
                z, x, y = inside if night else outside
                self.assertTrue(clear(center(x, y), z))
                self.a.update(pos=center(5, 7) if night else HOME.copy(), region=z)
                self.use(dict(talk=n))
                self.assertEqual(self.life.talk[0]['text'], late if night else day)
                self.assertIsNone(self.life.talk[1])
                self.f.act(0, 'bye', None)

    def test_walk_home_and_talk(self):
        self.life.offset = 18*HOUR-1
        self.use(dict(talk=0))
        resident = self.life.residents[0]
        pos = resident.pos
        for _ in range(300):
            self.f.tick(.075)
        self.assertEqual(resident.z, 9)
        self.assertEqual(pos, resident.pos)
        self.f.act(0, 'bye', None)
        for night in (True, False):
            self.life.offset = (19 if night else 8)*HOUR-self.f.now
            for _ in range(300):
                self.f.tick(.075)
                for r in self.life.residents[:len(PEOPLE)]:
                    self.assertTrue(clear(r.pos, r.z), (r.n, r.z, r.pos))
            for r in self.life.residents[:len(PEOPLE)]:  # test_tide_folk.py follows the others
                self.assertEqual(r.z, (r.inside if night else r.outside)[0])
                if night:
                    self.assertEqual(r.pos, center(*r.inside[1:]))

    def test_the_list_of_people_holds_only_whom_one_has_talked_to(self):
        self.b.update(region=1)
        met = lambda i: self.f.view(i)['met']
        self.assertEqual([[], []], [met(0), met(1)])
        self.use(dict(talk=0))
        self.assertEqual([[0], []], [met(0), met(1)])
        self.life.speak(self.f, 0, 4, False)  # also one with a part in the story
        self.assertEqual([0, 4], met(0))

    def test_shop_and_replay(self):
        for key in ('lab', 'tackle_shop', 'bakery'):
            n = ROOM_POS['room.'+key]
            self.a.update(region=n+OUTDOORS, pos=center(5, 7))
            self.use('counter')
            ticket = self.life.talk[0]['id']
            for i in [1, 0, 0]:
                self.f.act(i, 'buy', [ticket, 0])
            self.assertEqual(self.life.coins[1], 30)
        self.assertEqual(self.life.coins[0], 10)
        self.assertEqual(self.life.bags[0], dict(balls=11, bait=1, bread=1, autoBait=True))
        self.assertEqual(self.life.sprint[0], 0)
        self.life.coins[0] = 0
        self.f.act(0, 'buy', [self.life.talk[0]['id'], 0])
        self.assertEqual(self.life.bags[0]['bread'], 1)

    def test_the_owner_serves_in_the_evening(self):
        self.f.solo = True
        n = ROOM_POS['room.bakery']
        self.f.act(0, 'rest', 20)
        self.a.update(region=n+OUTDOORS, pos=center(7, 8))
        self.use('counter')
        panel = self.life.talk[0]
        self.assertEqual((PEOPLE[n][0], PEOPLE[n][5]), (panel['name'], panel['text']))
        self.assertTrue(panel['offers'])
        self.f.act(0, 'buy', [panel['id'], 0])
        self.assertLess(self.life.coins[0], 30)

    def test_supplies_and_limits(self):
        self.use(dict(talk=0))
        panel = self.life.talk[0]
        bag = self.life.bags[0]
        ticket = panel['id']
        for v in (ticket, [ticket, True], [ticket, -1], [ticket, 99], [ticket, 0, 0], ['bad', 0]):
            self.f.act(0, 'buy', v)
        self.assertEqual(self.life.coins[0], 30)
        self.f.act(0, 'buy', [ticket, 1])
        self.assertEqual(bag['balls'], 15)
        self.assertEqual(self.life.coins[0], 8)
        self.f.act(0, 'buy', [panel['id'], 1])
        self.assertEqual(bag['balls'], 15)
        self.life.coins[0] = 30
        bag['balls'] = 26
        self.f.act(0, 'buy', [panel['id'], 1])
        self.assertEqual(bag['balls'], 26)
        self.assertEqual(self.life.coins[0], 30)
        self.a['pos'] = center(5, 7)
        self.f.act(0, 'buy', [panel['id'], 0])
        self.assertEqual(bag['balls'], 26)
        self.assertIsNone(self.life.talk[0])
        self.assertEqual(self.f.view(1)['bag']['balls'], 10)

    def test_save_items_and_eat_later(self):
        bag = self.life.bags[0]
        bag.update(bread=2, bait=1)
        for v in (['autoSweet', False], ['autoBait', False], ['balls', True], ['bread', False],
                  ['autoBait', 1]):
            self.f.act(0, 'use', v)
        self.assertEqual(bag['balls'], 10)
        self.assertNotIn('autoSweet', bag)
        # Feeding berries was removed: feed is no longer a valid action.
        self.f.act(0, 'feed', max(self.f.wild)-1)
        self.assertNotIn('bonus', self.f.wild[max(self.f.wild)-1])
        self.use('pier')
        self.assertFalse(self.life.lines[0]['bait'])
        self.assertEqual(bag['bait'], 1)
        for _ in range(2):
            self.f.act(0, 'use', 'bread')
        self.assertEqual(bag['bread'], 1)
        self.assertEqual(self.f.view(0)['sprint'], 90)
        self.assertEqual(self.f.view(1)['sprint'], 90)  # shared with the friend on the map
        self.f.now += 90
        self.f.act(0, 'use', 'bread')
        self.assertEqual(bag['bread'], 0)

    def test_piers_and_catches(self):
        # Every shore can be reached and fished from. Before the bite the float only bobs; reeling
        # in starts a fight for the catch (see test_fishing). In Shipwreck Bay only after the fire.
        self.f.flags.update(bay='x', bay_rain='x', bay_bye='x', bay_sent='x', bay_day='0')
        for z, (x, y) in PIERS.items():
            self.assertEqual(MAPS[z]['rows'][y][x], '~')
            self.assertTrue(route(HOME, center(x, y-1), z, True))
            self.a.update(region=z, pos=HOME.copy())
            self.use('pier')
            self.assertEqual(self.a['pos'], center(x, y-1))
            line = self.f.view(0)['lines'][0]
            # The float lies on the water in front, a little way out.
            self.assertEqual(('wait', '~'), (line['phase'], MAPS[z]['rows'][line['y']][line['x']]))
            self.assertLessEqual(max(abs(line['x']-x), abs(line['y']-y)), 2)
            self.f.now = self.life.lines[0]['bite']
            self.f.act(0, 'reel', None)
            self.assertEqual(self.life.lines[0]['phase'], 'fight')
            self.f.act(0, 'reel', 'cut')
            self.assertIsNone(self.life.lines[0])
        self.assertEqual(self.life.bags[0]['balls'], 10)
        self.assertEqual(len(self.f.books[0]), 1)
        self.assertEqual(len(self.f.books[1]), 1)

    def test_misses_and_cancel(self):
        x, y = PIERS[REGION_INDEX['tide_town']]
        self.a.update(pos=center(x, y-1))
        self.life.bags[0]['bait'] = 1
        self.use([x, y])
        line = self.life.lines[0]
        self.assertAlmostEqual(line['end']-line['bite'], FISHING['window_bait']+FISHING['grace'])
        self.assertEqual(self.life.bags[0]['bait'], 0)
        self.f.act(0, 'reel', None)
        self.use('pier')
        self.f.tick(8)
        self.assertIsNone(self.life.lines[0])
        self.use('pier')
        self.f.act(0, 'axis', [1, 0])
        self.assertIsNone(self.life.lines[0])
        self.assertEqual(len(self.f.books[0]), 1)
        self.assertEqual(self.life.bags[0]['balls'], 10)

    def test_every_light_answers_from_both_ends(self):
        """Some lay on open ground after a map was rebuilt: the button was offered and nothing ever happened."""
        for n, (name, a, b, dark) in enumerate(PASSAGES):
            for z, x, y in (a, b):
                with self.subTest(name, region=REGION_IDS[z]):
                    self.setUp()
                    self.life.offset = 20*HOUR
                    self.assertFalse(clear(center(x, y), z), 'something must stand where the light comes from')
                    beside = next(center(*q) for q in neighbours(x, y) if clear(center(*q), z))
                    for p in (self.a, self.b):
                        p.update(region=z, pos=list(beside))
                    self.assertIn([x, y], [list(q) for q in self.f.view(0)['glints']])
                    self.use([x, y])
                    self.assertIn(n, self.life.found)

    def test_a_place_that_is_gone_says_so(self):
        self.f.notices[0] = None
        self.f.act(0, 'site', 'no_such_place')
        self.assertIn('刚才的动静消失了。', str(self.f.notices[0]))

    def test_secret_round_trips(self):
        self.f.offline[1] = True  # or the friend would have to walk along
        for n, (name, a, b, dark) in enumerate(PASSAGES):
            z, x, y = a
            self.a.update(region=z, pos=HOME.copy())
            self.b.update(region=z, pos=HOME.copy())
            self.use([x, y])
            if dark:
                self.assertNotIn(n, self.life.found)
                self.life.offset = 20*HOUR
                self.use([x, y])
            self.assertIn(n, self.life.found)
            self.f.tick(.05)
            read_all(self.f)
            self.assertIn(name, [r[0] for r in self.f.view(1)['routes']])
            for target in (b, a):
                self.use(dict(route=n))
                self.assertEqual(self.a['region'], target[0])
                self.assertTrue(clear(self.a['pos'], target[0]))
                self.f.tick(.05)
                read_all(self.f)

    def test_friends_side_by_side_decide_to_rest_together(self):
        f = self.f
        f.act(0, 'rest', 20)
        self.assertEqual(['rest_together']*2, [p[0] for p in f.panel])
        ticket = f.panel[0][1]
        f.act(0, 'pledge', [ticket, 'sleep'])
        f.act(1, 'pledge', [ticket, 'awake'])
        for _ in range(30):
            f.tick(.05)
        self.assertTrue(f.panel[0])  # they do not agree
        for cmd in (None, 'sleep'):  # let go, then press again
            f.act(0, 'pledge', [ticket, cmd])
            f.act(1, 'pledge', [ticket, cmd])
        for _ in range(25):
            f.tick(.05)
        self.assertEqual([None, None], f.panel)
        self.assertTrue(self.life.night(f.now))

    def test_rest(self):
        self.b['region'] = 5  # apart, each asks from their own bag
        self.f.act(0, 'rest', 20)
        self.assertFalse(self.life.night(0))
        self.assertEqual(self.f.view(1)['invitation'], 20)
        self.f.now = 22
        self.f.act(1, 'rest', 20)
        self.assertFalse(self.life.night(self.f.now))
        self.f.act(0, 'rest', 20)
        self.assertEqual(self.f.now, 22)
        self.assertEqual(self.f.view(1)['minutes'], 1200)
        self.f.solo = True
        self.f.act(0, 'rest', 8)
        self.assertEqual(self.f.view(0)['minutes'], 480)

    def test_forged_requests(self):
        for v in [{'route': 0}, {'talk': -1}, {'talk': 8}, {'prop': False}, 'counter', {'talk': {}},
                  [35, 41, 4]]:
            self.f.act(0, 'interact', v)
            self.assertIsNone(self.f.walk_to[0])
        for action in ['buy', 'rest', 'reel']:
            self.f.act(0, action, [])
        self.assertEqual(self.life.coins, [30, 30])
        self.assertEqual(self.life.talk, [None, None])
