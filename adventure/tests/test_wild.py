import math
import unittest
from collections import deque
from unittest.mock import patch

from activities.gym_puzzles import OPEN
from creatures.field_data import POOLS
from field.catalog import WORLD
from field.movement import OUTDOOR_COMPANION_GAP, direction
from field.population import POPULATION
from field.wild import Field
from rooms.session import Adventure
from world import seas
from world.gym_plans import PLANS
from world.regions import (
    GATES, HOME, MAPS, OUTDOORS, REGION_IDS, REGION_INDEX, ROOMS, ROOM_POS, SITES, START, TILE,
    TOWN, UPSTAIRS, ZONES, cell, center, clear, counter_cell, neighbours, outside, route, visible,
)
from world.terrain import MEADOW_COLUMNS, MEADOW_ROWS


class OnlySwimmers(unittest.TestCase):
    """Whoever only swims (seas.LIFE) is never met on land, on any map."""
    def field(self, seed):
        return Field([dict(partner=0), dict(partner=1)], False, seed=seed)

    def test_none_appears_on_land_on_any_map(self):
        for seed, (night, sky) in enumerate(((False, '晴'), (True, '晴'), (False, '雷雨'), (True, '雷雨'))):
            f = self.field(seed)
            with patch.object(f.life, 'night', lambda now, night=night: night):
                f.sky = sky
                for z in range(OUTDOORS):
                    for _ in range(6):
                        f.populate_wild_day(z)
            self.assertGreater(len(f.wild), 3000)
            self.assertEqual(set(), {(m['region'], m['key']) for m in f.wild.values()} & {
                (z, k) for z in range(OUTDOORS) for k in seas.SWIMMERS})

    def test_nor_does_a_habitat_call_one(self):
        from activities.skills import OBSTACLES
        for seed in range(12):
            f = self.field(seed)
            for o in OBSTACLES:
                if o.get('inside'):
                    f.habitats.clear()
                    f.call_habitat(o)
            called = {m['key'] for m in f.wild.values() if m.get('habitat') is not None}
            self.assertTrue(called)
            self.assertFalse(called & seas.SWIMMERS)

    def test_each_of_them_is_met_in_the_water_of_the_same_map(self):
        """Taken from the land, they are still to be found: every map that lists one has it in its sea."""
        lost = [(REGION_IDS[z], k) for z in range(OUTDOORS) for k in POOLS[z] if k in seas.SWIMMERS
                and k not in {row[0] for row in seas.LIFE.get(REGION_IDS[z], ())}]
        self.assertEqual([], lost)
        self.assertTrue({'lapras', 'magikarp', 'shellder'} <= seas.SWIMMERS)
        self.assertFalse(seas.SWIMMERS & {'psyduck', 'wooper', 'marill', 'seel', 'kabuto', 'krabby', 'squirtle'})

    def test_nor_does_the_companion_catch_one_ashore(self):
        for rid in ('white_sand', 'shipwreck_bay', 'starfall_lake'):
            for seed in range(12):
                f = self.field(seed)
                f.solo, f.next_ai = True, 0
                f.players[0]['region'] = REGION_INDEX[rid]
                f.books[1][1:] = []
                f.tick_companion()
                self.assertEqual(1, len(f.mate_news))
                self.assertNotIn(f.mate_news[0][1], seas.SWIMMERS)

    def test_one_that_was_asked_for_still_comes(self):
        """The hook pulls it ashore, and stories may place one."""
        f = self.field(3)
        self.assertEqual('magikarp', f.spawn(TOWN, list(HOME), 'magikarp')['key'])


class FieldTest(unittest.TestCase):
    def setUp(self):
        self.field = Field([dict(partner=0), dict(partner=1)], False, seed=7)
        self.a, self.b = self.field.players
        # Combat mechanics use a known low-level encounter; wild generation is tested separately.
        # The last three stand around the town centre, where these tests take place.
        last = max(self.field.wild)
        for n, dx, dy, level in ((last-2, -48, -24, 2), (last-1, 0, 48, 1), (last, 48, -24, 3)):
            spot = [HOME[0]+dx, HOME[1]+dy]
            self.field.wild[n].update(home=spot, pos=list(spot), level=level, face=direction(-dx, -dy))
        self.field.wild[last-1].update(key='meowth', rank=0, level=1)
        self.a['pos'] = HOME.copy()
        self.b['pos'] = [HOME[0]+30, HOME[1]]

    def test_layout_reachable_and_complete(self):
        self.assertEqual(OUTDOORS, len(WORLD['zones']))
        self.assertEqual(len(ROOMS), len(WORLD['rooms']))
        # 125 different species in all zones together; legends do not spawn in the wild.
        self.assertEqual(125, len(set().union(*POOLS)))
        self.assertTrue({m['key']
                         for m in self.field.wild.values()} <= set().union(*POOLS, {'scyther'}))
        self.assertTrue(set(WORLD['names']).issuperset(set().union(*POOLS)))
        connected = {TOWN}
        todo = deque(connected)
        while todo:
            z = todo.popleft()
            self.assertGreaterEqual(len(GATES[z]), 2 if z < OUTDOORS else 1)
            # gyms with a puzzle: it must be possible to walk from the door to the leader
            gym = PLANS.get(REGION_IDS[z])
            reached = {cell(HOME) if z < OUTDOORS else (gym['door'], gym['entry']) if gym
                       else (5, 7)}
            cells = deque(reached)
            while cells:
                for xy in neighbours(*cells.popleft()):
                    if xy not in reached and clear(center(*xy), z):
                        reached.add(xy)
                        cells.append(xy)
            for g in GATES[z]:
                self.assertIn((g['x'], g['y']), reached)
                self.assertTrue(clear(center(*g['landing']), g['to']))
                self.assertTrue(any(r['to'] == z for r in GATES[g['to']]))
                if g['to'] not in connected:
                    connected.add(g['to'])
                    todo.append(g['to'])
            if z < OUTDOORS:
                self.assertEqual((64, 48), (len(MAPS[z]['rows'][0]), len(MAPS[z]['rows'])))
                self.assertGreater(len(SITES[z]), ZONES[z].get('population', POPULATION))
                self.assertTrue(all(cell(q) in reached for q in SITES[z]))
                self.assertTrue(all(cell(m['pos']) in reached
                                    for m in self.field.local[z].values()))
            elif gym:
                self.assertIn((gym['stage'][0], gym['stage'][1]+1), reached)
            elif 'counter' in MAPS[z].get('room', dict(counter=None)):
                # A room without a counter: test_rooms walks to everything in it.
                self.assertIn(counter_cell(z), reached, REGION_IDS[z])
        # The upper floors of Sprout Biotech have no street door, but stairs from floor to floor.
        self.assertEqual(len(connected), len(MAPS))
        for rid, (down, landing) in UPSTAIRS.items():
            self.assertEqual(REGION_INDEX[down], GATES[REGION_INDEX[rid]][0]['to'])
            self.assertIn(REGION_INDEX[down], connected)
            self.assertTrue(clear(center(*landing), REGION_INDEX[down]))

    def test_opening_maps_use_approved_wild_pools(self):
        from world.regions import Z
        from creatures.field_data import partner_rarity, WEIGHTS
        expected = {
            'tide_town': 'meowth psyduck marill pichu seel eevee ditto',
            'windmill_meadow': 'ponyta nidoran-m hoppip swablu torchic jolteon snorlax',
            'ranch': 'mareep igglybuff sentret togepi kangaskhan ralts espeon',
        }
        self.assertEqual([73, 22, 5], [sum(WEIGHTS[:3]), sum(WEIGHTS[3:5]), sum(WEIGHTS[5:])])
        f = self.field
        f.sky = '小雨'
        for region, pool in expected.items():
            z = Z(region)
            pool = pool.split()
            self.assertEqual(pool, POOLS[z])
            self.assertTrue({m['key'] for m in f.local[z].values()} <= set(pool))
            for _ in range(100):
                m = f.spawn(z, SITES[z][0])
                self.assertIn(m['key'], pool)
                f.take(m)
            for m in f.local[z].values():
                self.assertEqual(pool.index(m['key']), m['rank'])
                self.assertEqual(('normal', 'rare',
                                  'very-rare')[(m['rank'] >= 3) + (m['rank'] >= 5)],
                                 partner_rarity(m['key'], m['rank']))
                lo, hi = ZONES[z]['wild']
                self.assertTrue(lo <= m['level'] <= hi)

    def test_shared_daily_population(self):
        from activities.life import HOUR
        from world.regions import Z, REGION_IDS
        f = Field([dict(partner=0), dict(partner=1)], False, seed=7)
        z = Z('ranch')
        self.assertNotEqual(set(POOLS[z]), {m['key'] for m in f.local[z].values()})
        f.players[0].update(region=z, pos=list(SITES[z][0]))
        f.players[1].update(region=z, pos=list(SITES[z][0]))
        initial = set(f.local[z])
        f.take(f.local[z][next(iter(initial))])
        remaining = set(f.local[z])
        f.now += 40
        f.view(0)
        f.view(1)
        self.assertEqual(remaining, set(f.local[z]))
        f.life.offset += 24*HOUR
        f.view(0)
        fresh = set(f.local[z])
        self.assertEqual(POPULATION, len(fresh))
        self.assertFalse(initial & fresh)
        self.assertEqual(f.life.day(f.now), f.wild_days[REGION_IDS[z]])
        f.view(1)
        f.players[0]['region'] = TOWN
        f.view(0)
        f.players[0]['region'] = z
        f.view(0)
        self.assertEqual(fresh, set(f.local[z]))

    def use(self, seat, value):
        self.field.act(seat, 'interact', value)
        for _ in range(400):
            self.field.tick(.075)
            if not self.field.walk_to[seat]:
                break
        self.assertIsNone(self.field.walk_to[seat])

    def test_roundtrip_and_independent_rooms(self):
        from stories.bay_data import HOMECOMING
        from world.places import GYM_STAFF
        f = self.field
        f.seen[0].update({key: '胜利' for key in GYM_STAFF})
        f.offline[1] = True  # leaving together is tested in test_exits.py
        # with the puzzles solved, the way out from the middle of the room is free as well
        f.flags.update({OPEN+plan['leader']: 'x' for plan in PLANS.values()})
        # the story is over: the old school, the village and the hold of the wreck can be entered
        f.flags.update(school='1', school_end='stay', village='散去幻境', bay='已救出')
        f.offline[1] = True  # otherwise the far friend would have to come along
        f.bay_houses = None  # look at the progress again: the huts are repaired
        f.seen[0][HOMECOMING] = '1'  # and the first look at Gyarados by the pier is over
        for z, gates in enumerate(GATES):
            if outside(z) in f.roadworks:
                continue
            for n, gate in enumerate(gates):
                gym = PLANS.get(REGION_IDS[z])
                self.a.update(region=z, pos=HOME.copy() if z < OUTDOORS
                              else center(gym['stage'][0], gym['stage'][1]+1) if gym
                              else center(5, 7))
                self.use(0, n)
                # roadworks ahead: closed, with an explanation on coming close
                if f.under_works(z, gate['to']):
                    self.assertEqual(self.a['region'], z)
                    self.assertIn('修路', f.notices[0][1])
                    continue
                self.assertEqual(self.a['region'], gate['to'], gate)
                # a road ends some steps inside, a door right at it
                self.assertEqual(self.a['pos'], f.arrival_place(gate['to'], 0, gate['landing'])
                                 if gate['kind'] == 'gate' and gate['to'] < OUTDOORS else center(*gate['landing']))
                self.assertEqual(self.b['region'], TOWN)
                if gate['kind'] == 'door':
                    self.assertEqual([], f.view(0)['wild'])
                    self.use(0, 'inspect')
                    self.assertIn(gate['to'], f.view(0)['finds'])
                    self.use(0, 0)
                    self.assertEqual(self.a['region'], z)
        shut = [r for r in ROOMS if r[0] in f.roadworks]
        self.assertEqual(len(f.finds[0]), len(ROOMS)-len(UPSTAIRS)-len(shut))
        self.assertEqual(f.finds[0], f.finds[1])  # searched for both

    def test_cross_region_targets_and_harvest(self):
        f = self.field
        # Shaking a tree gives no berries, it only startles wild partners nearby; the same tree
        # can be shaken once in 45 seconds.
        self.use(0, [17, 14])
        self.assertNotIn('special', f.life.bags[0])
        self.assertTrue(f.notices[0])
        self.use(1, [17, 14])
        self.assertEqual(f.notices[1][1], '刚刚找过了')
        self.a['pos'] = HOME.copy()
        f.offline[1] = True  # nobody to wait for
        ident = max(f.wild)
        f.wild[ident].update(pos=center(32, 23))
        f.offline[1] = True  # the friend stays here; leaving together is tested in test_exits.py
        self.use(0, 2)
        self.assertEqual(self.a['region'], 5)
        self.assertEqual(f.view(0)['events'], [None, None])
        f.wild[ident]['pos'] = self.a['pos'].copy()
        for action in ['throw', 'challenge', 'approach']:
            f.act(0, action, ident)
        self.assertIn(ident, f.wild)
        self.assertIsNone(f.fights[0])
        self.assertIsNone(f.tracking[0])
        self.assertTrue(all(m[0] != ident for m in f.view(0)['wild']))
        with patch.object(f, 'wander') as spy:
            for _ in range(3):
                f.tick(.075)
            self.assertTrue(spy.called)
            self.assertEqual({call.args[0]['region'] for call in spy.call_args_list}, {5, TOWN})

    def test_solo_crossing_and_cancellation(self):
        f = self.field
        f.solo = True
        f.act(0, 'interact', 0)
        f.act(0, 'axis', [0, 0])
        self.assertIsNone(f.walk_to[0])
        for v in [True, 9999, [], {}, None, [-1, 2], ['3', '4'], 'inspect']:
            f.act(0, 'interact', v)
            self.assertIsNone(f.walk_to[0])
        self.use(0, 0)
        self.assertEqual(self.a['region'], 8)
        self.assertEqual(self.b['region'], 8)
        gap = math.dist(self.a['pos'], self.b['pos'])
        self.assertGreaterEqual(gap, TILE)
        self.assertLessEqual(gap, OUTDOOR_COMPANION_GAP)

    def test_throw_exclusive_and_respawn(self):
        f = self.field
        ident = max(f.wild)-1
        # No direct throw at the same level; the lead partner has to be 3 levels above.
        f.act(1, 'throw', ident)
        self.assertEqual(len(f.books[1]), 1)
        self.assertEqual(f.life.bags[1]['balls'], 10)
        f.books[1][0]['level'] = 4
        rate = f.chance(1, f.wild[ident])
        self.assertGreater(rate, 0)
        with patch.object(f.rng, 'randrange', return_value=rate-1):
            f.act(1, 'throw', ident)
        f.act(0, 'throw', ident)
        self.assertEqual([1, 2], list(map(len, f.books)))
        self.assertEqual([b['balls'] for b in f.life.bags], [10, 9])
        self.assertNotIn(ident, f.wild)
        f.act(1, 'lead', 1)
        self.assertEqual(self.b['lead'], 'meowth')
        self.assertEqual(self.b['partner'], 1)
        for _ in range(480):
            f.tick(.075)
        self.assertEqual(len(f.wild),
                         sum(ZONES[z].get('population', POPULATION) for z in range(OUTDOORS))+2)
        self.assertNotIn(ident, f.wild)
        self.assertNotEqual(f.view(1)['book'], f.view(0)['book'])

    def test_obstacles_distance_and_untrusted_actions(self):
        f = self.field
        _, x, y, *_ = ROOMS[ROOM_POS['room.lab']]
        self.assertFalse(visible(center(x, y+1), center(x, y-3)))
        self.assertFalse(route(HOME, center(x, y)))
        self.assertFalse(route(HOME, center(55, 19)))  # garden fence
        self.assertTrue(route(HOME, center(55, 18)))
        for a in ['throw', 'feed', 'lead', 'move', 'axis', 'approach']:
            for val in (1, True, -1, 99999, None, '0', {}, [1, {}], [1e20, 0], [0, float('nan')]):
                f.act(0, a, val)
        f.tick(.075)
        self.assertEqual(self.a['pos'], HOME)
        self.assertEqual(self.a['slot'], 0)
        self.assertEqual(len(f.books[0]), 1)
        self.assertEqual(f.events, [None, None])

    def test_sneak_throw_and_escape(self):
        f = self.field
        ident = max(f.wild)-1
        m = f.wild[ident]
        m['face'] = 3  # towards the trainer
        for book in f.books:
            book[0]['level'] = 4
        # Meowth 34 + advantage 15 = 49 (within 64 pixels, so nothing off for distance), and +14
        # once sneaking counts.
        self.assertEqual(f.chance(0, m), 49)
        f.act(0, 'sneak', None)
        self.assertEqual(f.chance(0, m), 49)
        f.tick(.61)
        self.assertEqual(f.chance(0, m), 63)
        with patch.object(f.rng, 'randrange', return_value=99):
            f.act(0, 'throw', ident)
        self.assertEqual('escaped', f.events[0][1])
        self.assertEqual(f.life.bags[0]['balls'], 9)
        self.assertIn(ident, f.wild)
        self.assertEqual(len(f.books[0]), 1)
        pos = m['pos'].copy()
        for _ in range(9):
            f.tick(.075)
        self.assertGreater(math.dist(m['pos'], pos), 10)
        self.a['pos'] = self.b['pos'] = pos
        f.now += 2
        self.assertEqual(f.capture(0, m).reason, '警觉')
        self.assertGreater(f.chance(1, m), 0)
        with patch.object(f.rng, 'randrange', return_value=0) as roll:
            f.act(0, 'throw', ident)
            roll.assert_not_called()
        f.act(0, 'challenge', ident)
        self.assertIsNotNone(f.fights[0])
        f.finish(0, 'retreat')
        self.assertEqual(f.capture(0, m).reason, '警觉')

    def test_empty_bag_and_victory_refill(self):
        f = self.field
        f.life.bags[0]['balls'] = 0
        f.life.coins[0] = 0
        ident = max(f.wild)-1
        with patch.object(f.rng, 'randrange', return_value=0) as roll:
            f.act(0, 'throw', ident)
            roll.assert_not_called()
        f.act(0, 'challenge', ident)
        f.finish(0, 'loss')
        self.assertEqual(f.life.bags[0]['balls'], 0)
        f.act(0, 'ok', None)
        f.act(0, 'challenge', ident)
        f.finish(0, 'victory')
        self.assertEqual(f.results[0]['refill'], 1)
        self.assertEqual(f.results[0]['coins'], 3)
        self.assertEqual(f.life.bags[0]['balls'], 1)
        self.assertEqual(f.life.bags[1]['balls'], 10)

    def test_crush_and_level_limits(self):
        f = self.field
        m = f.wild[max(f.wild)-1]
        ident = m['id']
        f.act(0, 'sneak', None)
        f.tick(.65)
        # The same level and 1 or 2 above are not enough: battle only.
        for level in (1, 2, 3):
            f.books[0][0]['level'] = level
            self.assertEqual(f.capture(0, m).reason, '先对战')
            self.assertEqual(f.chance(0, m), 0)
        with patch.object(f.rng, 'randrange', return_value=0) as roll:
            f.act(0, 'throw', ident)
            roll.assert_not_called()
        self.assertEqual(f.life.bags[0]['balls'], 10)
        # 34 + advantage 15 + sneaking 14 = 63; +8 from behind; +3 for each further level, at most
        # +30; 85 at most in all.
        f.books[0][0]['level'] = 4
        m['face'] = 3  # towards the trainer
        self.assertEqual(f.chance(0, m), 63)
        m['face'] = 7
        self.assertEqual(f.chance(0, m), 71)
        f.books[0][0]['level'] = 6
        self.assertEqual(f.chance(0, m), 77)
        f.books[0][0]['level'] = 10
        self.assertEqual(f.chance(0, m), 85)
        m['rank'] = 5
        self.assertEqual(f.capture(0, m).reason, '稀有')
        self.assertEqual(f.chance(0, m), 0)

    def test_wild_health_scales_with_actual_battle_team(self):
        from battle.encounter import member
        from battle.trials import difficulty
        f = self.field
        ident = max(f.wild)-1
        m = f.wild[ident]
        for key in ('pichu', 'sentret', 'mareep'):
            f.add_mon(0, member(key, 3, TOWN))
        # With a single partner of level 1 or 2 opponents only have 55% health, at the very
        # beginning; at level 3 it is back to normal.
        for size, level, health in [(1, 1, .55), (1, 2, .55), (1, 3, .75), (2, 3, .90), (3, 3, 1.0),
                                    (4, 3, 1.0)]:
            with self.subTest(size=size, level=level):
                f.party[0] = list(range(size))
                f.books[0][0]['level'] = level
                grade = next(w[18] for w in f.view(0)['wild'] if w[0] == ident)
                self.assertEqual(difficulty(f, 0, m['key'], m['level'], health=health), grade)
                f.act(0, 'challenge', ident)
                try:
                    fight = f.fights[0]
                    self.assertEqual(min(size, 3), len(fight.slots))
                    self.assertEqual(health, fight.game.spec['parties'][1][0]['health'])
                    self.assertEqual(health, fight.game.spec['field'][1]['health'])
                finally:
                    if f.fights[0]:
                        f.finish(0, 'retreat')

    def test_victory_knocks_down_then_throw(self):
        f = self.field
        ident = max(f.wild)-1
        m = f.wild[ident]
        f.act(0, 'challenge', ident)
        self.assertNotIn(ident, f.wild)
        f.finish(0, 'victory')
        self.assertEqual(f.results[0]['down'], 20)
        self.assertEqual(f.view(1)['wild'][[w[0] for w in f.view(1)['wild']].index(ident)][8], 20)
        coins = f.life.coins[0]
        # The countdown the friend sees is capped at 20 seconds, and it also starts when a
        # disconnect clears the result.
        f.offline[0] = True
        self.a['moving'] = True
        f.tick(.075)
        f.offline[0] = False
        self.assertIsNone(f.results[0])
        self.assertLessEqual(m['down']-f.now, 20)
        # After the win it lies there and is not replaced at once.
        self.assertIn(ident, f.wild)
        self.assertFalse(f.respawn)
        info = f.capture(0, m)
        self.assertTrue(info.down)
        self.assertEqual(info.reason, '')
        self.assertEqual(info.rate, 79)  # Sentret 34 + lying down 45
        # The friend may throw as well, and nobody can fight it again.
        self.assertEqual(('', True), (f.capture(1, m).reason, f.capture(1, m).down))
        f.act(1, 'challenge', ident)
        f.act(0, 'challenge', ident)
        self.assertEqual([None, None], f.fights)
        self.assertEqual(f.life.bags[1]['balls'], 10)
        # It lies still.
        pos = m['pos'].copy()
        m['next'] = 0
        for _ in range(10):
            f.tick(.075)
        self.assertEqual(m['pos'], pos)
        # After breaking free it still lies there and can be thrown at again; the catch does not
        # pay the coins twice.
        with patch.object(f.rng, 'randrange', return_value=99):
            f.act(0, 'throw', ident)
        self.assertEqual(f.events[0][1], 'escaped')
        self.assertIn(ident, f.wild)
        self.assertEqual(f.capture(0, m).reason, '')
        f.now += 1.3
        with patch.object(f.rng, 'randrange', return_value=0):
            f.act(0, 'throw', ident)
        self.assertEqual(f.events[0][1], 'caught')
        self.assertEqual(len(f.books[0]), 2)
        # For the reward window: new species, level, size of the book (2 = first catch of one's
        # own).
        self.assertTrue(f.events[0][10])
        self.assertEqual(f.events[0][11], m['level'])
        self.assertEqual(f.events[0][13], 2)
        self.assertEqual(f.life.coins[0], coins)
        self.assertEqual(f.life.bags[0]['balls'], 8)
        self.assertNotIn(ident, f.wild)
        self.assertFalse(f.respawn)

    def test_knocked_down_gets_up_and_leaves(self):
        f = self.field
        ident = max(f.wild)-1
        f.act(0, 'challenge', ident)
        f.finish(0, 'victory')
        # No countdown while the result is open (at most DOWN_HOLD seconds); the 20 seconds start
        # with "continue exploring".
        f.now += 30
        self.a['moving'] = True
        f.tick(.075)
        self.assertIn(ident, f.wild)
        f.act(0, 'ok', None)
        self.assertAlmostEqual(f.wild[ident]['down']-f.now, 20)
        f.now += 20.1
        self.a['moving'] = True
        f.tick(.075)
        self.assertNotIn(ident, f.wild)
        self.assertFalse(f.respawn)
        self.assertIn('跑进了草丛', f.notices[0][1])
        self.assertFalse(f.downed)

    def test_aggressive_charges_and_engages(self):
        # Aggressive wild partners show an exclamation mark, then charge at whoever walks by, and
        # start a battle on contact; not in towns.
        f = self.field
        f.solo = True
        for town in (True, False):
            z = TOWN if town else 5
            m = next(iter(f.local[z].values()))
            m.update(key='mankey', level=1, rank=0, temper_state={}, next=0, until=0, down=0)
            self.a.update(region=z, pos=[m['pos'][0]+70, m['pos'][1]], sneak=False, moving=True)
            m['home'] = m['pos'].copy()
            f.notice_arrivals()  # long since here
            f.grace[0] = f.cooldown[0] = 0
            if not visible(m['pos'], self.a['pos'], z):
                self.skipTest('spawn has no line of sight')
            emotes = set()
            for n in range(80):
                # Walks up and down: whoever stands still is left in peace (test_left_alone.py).
                f.axis[0] = (0, (1, -1)[n//4 % 2], f.now+1)
                f.tick(.075)
                row = [w for w in f.view(0).get('wild', []) if w[0] == m['id']]
                if row:
                    emotes.add(row[0][16])
                if f.fights[0]:
                    break
            if town:
                self.assertIsNone(f.fights[0])
                self.assertNotIn(3, emotes)
            else:
                self.assertIn(3, emotes)
                self.assertIsNotNone(f.fights[0])
                self.assertIn('扑了过来', f.notices[0][1])
                f.finish(0, 'retreat')
                self.assertGreater(f.grace[0], f.now)

    def test_busy_states_block_aggression(self):
        # An open panel, holding breath and a pending invitation count as busy; the protection
        # after a battle starts when the result is closed.
        f = self.field
        for attr in ('panel', 'lurk'):
            getattr(f, attr)[0] = ('x', 1)
            self.assertTrue(f.busy(0))
            getattr(f, attr)[0] = None
        self.assertFalse(f.busy(0))
        ident = max(f.wild)-1
        f.act(0, 'challenge', ident)
        f.finish(0, 'victory')
        f.now += 30
        f.act(0, 'ok', None)
        self.assertGreater(f.grace[0], f.now+9)

    def test_weather_holds_five_to_ten_minutes(self):
        f = self.field
        seen = []
        for sec in range(0, 2700, 30):
            f.life.offset = 160+sec-f.now
            f.start_weather()
            seen.append(f.sky)
        runs, last = [], None
        for s in seen:
            if s != last:
                runs.append(0)
                last = s
            runs[-1] += 30
        self.assertTrue(all(300 <= r <= 600 for r in runs[1:-1]), runs)

    def test_spawns_spread_evenly(self):
        # Spawn cells of every zone keep a minimum distance, by farthest-point sampling and not by
        # luck; test_spread checks more than 30 seeds.
        from field.spacing import spread
        from random import Random
        f = self.field
        for z in range(OUTDOORS):
            homes = [m['home'] for m in f.local[z].values()]
            self.assertGreaterEqual(len(homes), ZONES[z].get('population', POPULATION))
            gaps = [min(math.dist(a, b) for b in homes if b is not a) for a in homes]
            self.assertGreater(min(gaps), 40, z)
        for seed in range(32):
            rng = Random(seed)
            for z in range(OUTDOORS):
                homes = spread(z, ZONES[z].get('population', POPULATION), rng)
                self.assertGreater(min(math.dist(a, b) for i, a in enumerate(homes)
                                       for b in homes[i+1:]), 2*TILE, (seed, z))

    def test_range_and_solo_companion(self):
        f = self.field
        m = f.wild[max(f.wild)-1]
        m.update(pos=center(32, 21), face=0)
        f.act(0, 'sneak', None)
        f.tick(.65)
        self.assertEqual(f.capture(0, m).quiet, 0)
        m.update(pos=center(32, 18))
        self.assertIsNone(f.capture(0, m))
        f.solo = True
        shy = f.wild[max(f.wild)]
        # A fixed species, because the pace of strolling depends on it and not on what happened to
        # spawn.
        shy.update(key='meowth', next=0)
        self.b['pos'] = shy['pos'].copy()
        f.tick(.25)
        self.assertLess(math.hypot(*shy['velocity']), 20)

    def test_approach_stops_at_throw_range(self):
        f = self.field
        m = f.wild[max(f.wild)]
        # a fixed species, whatever happened to spawn
        m.update(pos=center(32, 18), next=10, key='pidgey', rank=1)
        f.act(0, 'approach', m['id'])
        for _ in range(25):
            f.tick(.075)
        self.assertTrue(48 < math.dist(self.a['pos'], m['pos']) < 63)
        self.assertEqual(f.capture(0, m).reason, '先对战')
        self.assertFalse(self.a['moving'])

    def test_adventure_entry_and_isolation(self):
        a = Adventure()
        a.start_solo(a.revision, dict(name='小安', look=0))
        self.assertEqual('pick', a.kind)
        a.choose(0, [3])
        self.assertEqual('field', a.kind)
        self.assertEqual(len(a.view(0)['scene']['book']), 1)
        self.assertEqual(a.players[0]['pos'], START)
        self.assertEqual(a.players[1]['pos'], [START[0]+OUTDOOR_COMPANION_GAP, START[1]])
        self.assertTrue(all(clear(p['pos'], TOWN) for p in a.players))
        self.assertTrue(route(START, HOME, TOWN, travel=True))
        self.assertFalse(any(x in MEADOW_COLUMNS and y in MEADOW_ROWS
                             for x, y in (cell(m['home']) for m in a.field.local[TOWN].values())))
        a.act(0, dict(action='sneak', rev=a.revision-1))
        self.assertFalse(a.players[0]['sneak'])
        a.act(0, dict(action='move', value=center(32, 18), rev=a.revision))
        for _ in range(100):
            a.tick(.075)
        distance = math.dist(a.players[0]['pos'], a.players[1]['pos'])
        self.assertGreaterEqual(distance, OUTDOOR_COMPANION_GAP-TILE/2)
        self.assertLessEqual(distance, OUTDOOR_COMPANION_GAP+TILE)
        self.assertLess(a.players[0]['pos'][1], HOME[1]-5*TILE)


if __name__ == '__main__':
    unittest.main()
