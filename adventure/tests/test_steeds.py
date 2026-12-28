"""The land mount (Rapidash): getting on and off, handling, jumping fences, doors, when it lets
riders down, two riders, Suzuno's lesson, and saves.
"""
import json
import math
import random
import subprocess
import tempfile
import unittest
from collections import deque
from pathlib import Path

from activities.mount_rules import NEED, RIDES, public
from activities.steeds import JUMPS
from field.signs import sign_center
from stories import ranch as ranch_story, reins as reins_story
from stories.reins import FLAGS, RANCH, STEED, TEACHER
from world.places import TRACKS
from world.regions import (
    FENCES, GATES, MAPS, OUTDOORS, PASSABLE, REGION_IDS, TILE, TOWN, Z, cell, center, clear,
    sign_landing,
)

from test_mounts import field, give as add, put, restored, run, saved_room

MEADOW, WIND, WOODS, BAY = Z('windmill_meadow'), Z('north_wind'), Z('fog_woods'), Z('shipwreck_bay')
GYM = Z('room.wind_gym')
DT = .05
TOP = RIDES['rapidash']['speed']


def horse(solo=True, z=RANCH, at=(26, 34), **extra):
    f = field(solo, None)
    n = steed(f)
    f.books[0][n].update(extra)
    put(f, 0, z, *at)
    if solo:
        put(f, 1, z, at[0]-1, at[1])
    f.grace[:] = [f.now+9999]*2
    return f


def steed(f, i=0, ready=True):
    n = add(f, i, 'rapidash', False)
    if ready:
        f.books[i][n]['walked'] = NEED
    return n


def up(f, i=0):
    f.act(i, 'interact', {'ride': 'on', 'id': 'land'})
    run(f, 1.6)
    r = f.players[i].get('ride')
    assert r and r['ph'] == 'ride', f.notices[i]
    return r


def off(f, i=0):
    f.act(i, 'interact', {'ride': 'off'})
    run(f, 1.4)
    assert not f.players[i].get('ride')


def does(f, i=0):
    return [d[:2] for d in (f.mount_view(i)['mount'] or dict(do=[]))['do']]


class Riding(unittest.TestCase):
    def test_get_on_run_and_get_off(self):
        f = horse()
        self.assertIn(['on', 'land'], does(f))
        f.act(0, 'interact', {'ride': 'on', 'id': 'land'})
        r = f.players[0]['ride']
        self.assertEqual('on', r['ph'])
        # it runs up from afar instead of appearing
        self.assertGreater(math.dist(r['glide'], r['at']), 60)
        run(f, 1.6)
        self.assertEqual('ride', r['ph'])
        # in solo play the companion sits behind
        self.assertEqual('ride', f.players[1]['ride']['ph'])
        self.assertIn(['off', ''], does(f))
        x = r['at'][0]
        run(f, .3, axis=(-1, 0))
        slow = r['v']
        run(f, 1.5, axis=(-1, 0))
        self.assertLess(slow, r['v'])
        self.assertGreater(r['v'], TOP*.8)
        self.assertLess(r['at'][0], x-120)
        off(f)
        for i in (0, 1):
            self.assertTrue(clear(f.players[i]['pos'], RANCH, f.walls(i, RANCH)))
        self.assertEqual('rapidash', f.players[0]['moor']['form'])

    def test_a_friend_on_a_horse_of_their_own_lands_beside_the_leader(self):
        for to in {g['to'] for g in GATES[RANCH]}:
            f = horse(solo=False)
            steed(f, 1)
            put(f, 1, RANCH, 28, 34)
            up(f, 1)
            door = next(g for g in GATES[RANCH] if g['to'] == to)
            f.pressed_at[:] = [f.now]*2
            f.gate_open = lambda *a: True
            f.players[0]['pos'] = f.players[1]['pos'].copy()
            f.cross(0, door)
            self.assertEqual([to, to], [p['region'] for p in f.players])
            self.assertLess(math.dist(f.players[0]['pos'], f.players[1]['pos']), 100)
            self.assertTrue(clear(f.players[1]['pos'], to, f.walls(1, to)))

    def test_a_hard_stop_rears_and_a_soft_one_does_not(self):
        f = horse(at=(28, 37))
        r = up(f)
        run(f, .35, axis=(-1, 0))
        run(f, 1.5)
        self.assertEqual((0, 0), (r['rear'], r['v']))
        put_ride(f, 28, 37)
        r = f.players[0]['ride']
        run(f, 1.4, axis=(-1, 0))
        x = r['at'][0]
        run(f, .2)
        self.assertGreater(r['v'], 60)  # it slides a little instead of stopping dead
        run(f, 1)
        self.assertEqual((1, 0), (r['rear'], r['v']))
        self.assertTrue(20 < x-r['at'][0] < 110, x-r['at'][0])

    def test_grass_is_slower_than_the_road(self):
        f = horse(z=RANCH, at=(8, 24))
        up(f)
        run(f, 1.6, axis=(1, 0))
        road = f.players[0]['ride']['v']
        put_ride(f, 41, 41)
        run(f, .9, axis=(1, 0))
        run(f, .2, axis=(1, 0))
        self.assertGreater(road, TOP*.97)
        self.assertLess(f.players[0]['ride']['v'], TOP*.88)

    def test_no_step_ends_on_the_border_of_a_blocked_cell(self):
        f, rng = horse(), random.Random(7)
        r, walls = up(f), f.walls(0, RANCH)
        rows = MAPS[RANCH]['rows']
        free = [(x, y) for y in range(1, len(rows)-1) for x in range(1, len(rows[0])-1)
                if clear(center(x, y), RANCH, walls)
                and any(not clear(center(x+n, y+m), RANCH, walls)
                        for n, m in ((1, 0), (0, 1), (-1, 0), (0, -1)))]
        f.steed_jump = lambda *a: False
        for dt in (.075, 1/30, .025):
            with self.subTest(dt=dt):
                bad = []
                for n in range(4000):
                    v, turn = rng.uniform(20, TOP), rng.randrange(16)*math.pi/8+rng.uniform(-.1, .1)
                    x, y = rng.choice(free)
                    for sign in (1, -1):  # so that the plain step ends just short of a border
                        ax, ay = math.cos(turn)*v*dt, math.sin(turn)*v*dt
                        edge = (x+(sign > 0))*TILE, (y+(sign > 0))*TILE
                        r['at'] = [min(max(round(e-d-sign*.004, 2), c*TILE), (c+1)*TILE-.01)
                                   for e, d, c in zip(edge, (ax, ay), (x, y))]
                        if clear(r['at'], RANCH, walls):
                            at = list(r['at'])
                            f.steed_step(0, r, turn, v, walls, dt, (ax, ay))
                            if not clear(r['at'], RANCH, walls):
                                bad.append((at, turn, v, r['at']))
                self.assertEqual([], bad[:3], len(bad))

    def test_running_along_a_wall_keeps_its_speed(self):
        f = horse()
        r, walls = up(f), {(20, 33), (21, 33), (22, 33), (23, 33), (24, 33), (25, 33)}
        for dt in (.075, 1/30, .025):
            r['at'] = [20*TILE+2., 34*TILE+.0]
            x = r['at'][0]
            for n in range(10):
                f.steed_step(0, r, -.3, 100, walls, dt, (1, -.3))
            self.assertAlmostEqual(x+10*100*dt*math.cos(.3), r['at'][0], delta=.06)
            self.assertEqual(34*TILE, r['at'][1])

    def test_turning_right_round_takes_a_moment(self):
        f = horse(at=(28, 37))
        r = up(f)
        run(f, 1.2, axis=(-1, 0))
        run(f, .05, axis=(1, 0))
        self.assertGreater(abs(r['a']), 2)  # no sudden turn
        run(f, 1.4, axis=(1, 0))
        self.assertLess(abs(r['a']), .2)
        self.assertGreater(r['v'], 60)

    def test_same_rule_as_the_others_before_it_lets_you_on(self):
        f = field(True, None)
        n = steed(f, ready=False)
        put(f, 0, RANCH, 20, 40)
        put(f, 1, RANCH, 20, 41)
        self.assertNotIn(['on', 'land'], does(f))
        f.act(0, 'interact', {'ride': 'on', 'id': 'land'})
        self.assertIsNone(f.players[0].get('ride'))
        f.grace[:] = [f.now+9999]*2
        for k in range(200):
            f.players[0]['pos'] = center(20+k % 2, 40)
            f.mount_steps(0, f.players[0])
        self.assertGreaterEqual(f.books[0][n]['walked'], NEED)
        self.assertIn('肯让你骑', f.notices[0][1])
        self.assertIn(['on', 'land'], does(f))

    def test_ponyta_says_what_it_will_become(self):
        self.assertEqual('rapidash', public()['later']['ponyta'])
        self.assertEqual('land', public()['rides']['rapidash']['kind'])

    def test_water_and_land_do_not_mix(self):
        f = horse(z=TOWN, at=(20, 34))
        self.assertIsNone(f.mount_ready(0))  # Rapidash does not enter water
        r = up(f)
        for _ in range(4):
            run(f, 1, axis=(0, 1))
        x, y = cell(r['at'])
        self.assertIn(MAPS[TOWN]['rows'][y][x], PASSABLE)
        self.assertEqual([], [m for m in f.local[TOWN].values() if m.get('water')])

    def test_distance_together_is_written_down(self):
        f = horse(at=(28, 34))  # on the open lawn: further west it runs into the trees between the turns
        up(f)
        for k in range(8):
            run(f, 1, axis=((-1, 0), (1, 0))[k % 2])
        self.assertGreaterEqual(f.books[0][f.players[0]['ride']['n']]['ridden'], 30)

    def test_garbage_is_harmless(self):
        f = horse()
        up(f)
        for action in ('axis', 'move', 'approach', 'interact', 'throw', 'challenge', 'site', 'sign', 'meet', 'shortcut', 'skill', 'warp'):
            for value in (None, [], [1], 'x', {}, [None, 2], {'talk': -4}, {'ride': 7}, -3, 10**9, [10**9, 4], {'skill': []}, True):
                f.act(0, action, value)
                f.tick(.05)


def put_ride(f, x, y, a=math.pi):
    for i in (0, 1):
        r = f.players[i].get('ride')
        if r:
            r.update(at=center(x, y), a=a, v=0)
            f.players[i]['pos'] = center(x, y)


class Refused(unittest.TestCase):
    def test_a_refused_warp_keeps_you_in_the_saddle(self):
        f = horse()
        up(f)
        f.act(0, 'warp', MEADOW)
        self.assertTrue(f.players[0].get('ride'))
        self.assertTrue(f.notices[0])

    def test_an_allowed_warp_always_goes(self):
        """Every place beside a signpost that can be reached on horseback: when the check says yes
        the warp works, instead of getting off and then being too far away.
        """
        f = horse()
        f.story_regions = lambda: set(range(OUTDOORS))
        r = up(f)
        sx, sy = sign_center(RANCH)
        gone = 0
        for dx in range(-44, 45, 8):
            for dy in range(-44, 45, 8):
                at = [sx+dx, sy+dy]
                if not clear(at, RANCH, f.walls(0, RANCH)) or cell(at) not in f.dry_land(0, RANCH):
                    continue
                f.signs[0] |= {RANCH, MEADOW}
                f.players[0].update(region=RANCH, pos=list(at), ride=dict(r, z=RANCH, at=list(at)))
                f.panel[0] = None
                if f.warp_refusal(0, MEADOW) is not None:
                    continue
                f.act(0, 'warp', MEADOW)
                self.assertEqual(MEADOW, f.players[0]['region'], (dx, dy))
                gone += 1
        self.assertGreater(gone, 10)

    def test_junk_from_the_client(self):
        f = horse()
        up(f)
        for action, value in (('move', [10**400, 5]), ('interact', [10**400, 5]), ('interact', [-1, 5]),
                              (['move'], None), ({}, None), (None, None)):
            f.act(0, action, value)
        self.assertTrue(f.players[0].get('ride'))


class Jumping(unittest.TestCase):
    def test_every_low_thing_lands_on_ground_you_can_walk_to(self):
        """At every jump both landing cells lead to the signpost: jumping never locks anyone in
        and is no shortcut past the story.
        """
        f = horse()
        for z, cells in JUMPS.items():
            main = f.dry_land(0, z)
            tried = 0
            for x, y in cells:
                self.assertNotIn(MAPS[z]['rows'][y][x], PASSABLE)
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    here = x-dx, y-dy
                    if not clear(center(*here), z, f.walls(0, z)):
                        continue
                    r = dict(z=z, at=center(*here), v=150, form='rapidash')
                    f.players[0].update(region=z, pos=center(*here))
                    if f.steed_jump(0, r, math.atan2(dy, dx), 150, 40):
                        tried += 1
                        self.assertIn(cell(r['hop'][3:5]), main, (REGION_IDS[z], x, y))
            self.assertGreater(tried, 0, REGION_IDS[z])

    def test_props_leave_a_way_round(self):
        """Walkers get around every low fence without a long detour."""
        for z, cells in JUMPS.items():
            for x, y in cells:
                for a, b in (((x-1, y), (x+1, y)), ((x, y-1), (x, y+1))):
                    if clear(center(*a), z) and clear(center(*b), z):
                        self.assertLess(steps(z, a, b), 26, (REGION_IDS[z], x, y))

    def test_running_at_a_rail_clears_it(self):
        f = horse(at=(27, 34))
        r = up(f)
        hop = run(f, 3, axis=(-1, 0), until=lambda: r.get('hop'))
        self.assertTrue(hop)
        high = [r['at'][0]]
        while r.get('hop'):
            f.tick(.05)
            high.append(r['at'][0])
        self.assertLess(cell(r['at'])[0], 19)
        self.assertEqual(sorted(high, reverse=True), high)
        self.assertEqual(1, r['jumps'])
        self.assertGreater(r['v'], 100)

    def test_standing_against_it_also_jumps_but_not_sideways(self):
        f = horse(at=(20, 34))
        r = up(f)
        put_ride(f, 20, 34)
        run(f, 1.2, axis=(-1, 0))
        self.assertEqual(1, r['jumps'])
        put_ride(f, 20, 34, math.pi/2)
        run(f, .4, axis=(0, 1))
        self.assertEqual(1, r['jumps'])

    def test_a_fence_is_never_jumped_lengthwise(self):
        f = horse(z=TOWN, at=(41, 25))
        x, y, n = max(FENCES, key=lambda q: q[2])
        self.assertGreater(n, 1)
        self.assertFalse(f.steed_over(0, TOWN, center(x-1, y), center(x+n, y)))

    def test_it_swerves_round_a_tree_but_stops_at_a_wall(self):
        f = horse(at=(28, 37))
        r = up(f)
        put_ride(f, 28, 37)
        plain = f.walls
        f.walls = lambda i, z: plain(i, z) | {(24, 37)}
        run(f, 1.5, axis=(-1, 0))
        self.assertLess(cell(r['at'])[0], 23)
        self.assertEqual(0, r['hit'])
        put_ride(f, 28, 37)
        f.walls = lambda i, z: plain(i, z) | {(24, y) for y in range(20, 48)}
        run(f, 2, axis=(-1, 0))
        self.assertGreaterEqual(cell(r['at'])[0], 25)

    def test_the_audit_finds_nothing_on_two_maps(self):
        """walk_audit.py checks all maps; two small ones run here, so that nobody misses it
        breaking.
        """
        import walk_audit
        for rid in ('orchard_slope', 'mist_pines'):
            stuck, cut, jumps, bad = walk_audit.audit_land(Z(rid), walk_audit.land_field())
            self.assertEqual(({}, [], []), (stuck, cut, bad), rid)
            self.assertGreater(jumps, 0)

    def test_nobody_on_foot_gets_over(self):
        f = horse(at=(20, 34))
        run(f, 2, axis=(-1, 0))
        self.assertGreaterEqual(cell(f.players[0]['pos'])[0], 20)

    def test_a_wall_behind_the_rail_is_refused(self):
        f = horse(at=(20, 34))
        r = up(f)
        put_ride(f, 20, 34)
        plain = f.walls
        f.walls = lambda i, z: plain(i, z) | {(18, 33), (18, 34), (18, 35)}
        run(f, 1.5, axis=(-1, 0))
        self.assertEqual(0, r['jumps'])
        self.assertGreaterEqual(cell(r['at'])[0], 20)


def steps(z, a, b):
    seen, todo = {a: 0}, deque([a])
    while todo:
        c = todo.popleft()
        if c == b:
            return seen[c]
        for n in ((c[0]+1, c[1]), (c[0]-1, c[1]), (c[0], c[1]+1), (c[0], c[1]-1)):
            if n not in seen and clear(center(*n), z):
                seen[n] = seen[c]+1
                todo.append(n)
    return 999


class ByItself(unittest.TestCase):
    """It lets its rider down when it should, and is still there on coming out."""
    def test_a_door_near_and_far(self):
        for at in ((29, 30), (25, 40)):
            f = horse(at=at)
            up(f)
            door = next(n for n, g in enumerate(GATES[RANCH]) if g['to'] == GYM)
            f.act(0, 'interact', door)
            self.assertTrue(run(f, 12, until=lambda: f.players[0]['region'] == GYM), at)
            p = f.players[0]
            self.assertIsNone(p.get('ride'))
            self.assertIsNone(f.players[1].get('ride'))
            run(f, 40)
            self.assertEqual(RANCH, p['moor']['z'])  # it waits however long one stays indoors
            f.cross(0, GATES[GYM][0])
            run(f, 1)
            self.assertIn('moor', p)
            self.assertLess(math.dist(p['moor']['at'], p['pos']), 110)
            self.assertIn(['on', 'land'], does(f))
            f.act(0, 'interact', {'ride': 'on', 'id': 'land'})
            self.assertIn('glide', p['ride'])

    def test_a_road_out_is_ridden_through(self):
        f = horse(at=(30, 39))
        r = up(f)
        gate = next(n for n, g in enumerate(GATES[RANCH]) if (g['x'], g['y']) == (32, 43))
        to = GATES[RANCH][gate]['to']
        f.act(0, 'interact', gate)
        self.assertTrue(run(f, 8, until=lambda: f.players[0]['region'] == to))
        for i in (0, 1):
            self.assertEqual(('ride', to), (f.players[i]['ride']['ph'], f.players[i]['ride']['z']))
            self.assertIn(to, f.visited[i])
        run(f, .5)
        self.assertTrue(clear(r['at'], to))

    def test_nobody_is_called_in_the_saddle_or_while_getting_off(self):
        f = horse(at=cell(center(*ranch_story.RUN_FROM)))
        f.seen[0][ranch_story.CALL] = 1
        r = up(f)
        del f.seen[0][ranch_story.CALL]
        f.tide_story['active'] = True
        run(f, 1)
        self.assertEqual((None, 'ride'), (f.panel[0], r['ph']))
        f.act(0, 'interact', {'ride': 'off'})
        self.assertTrue(run(f, 4, until=lambda: f.panel[0]))
        self.assertEqual(ranch_story.CALL, f.panel[0][0])
        self.assertNotIn('ride', f.players[0])

    def test_a_friend_who_follows_a_rider_leaves_them_in_the_saddle(self):
        f = horse(solo=False)
        up(f)
        gate = next(g for g in GATES[RANCH] if g['to'] == Z('white_sand'))
        f.players[0]['pos'] = f.players[0]['ride']['at'] = center(gate['x'], gate['y']-3)
        f.players[1].update(region=RANCH, pos=center(12, 20))
        f.steed_carry(0, lambda seat: f.cross(seat, gate))
        self.assertEqual(RANCH, f.players[0]['region'])
        f.act(1, 'along', [f.departing_view(1)['ticket'], True])
        self.assertEqual([gate['to']]*2, [p['region'] for p in f.players])
        self.assertEqual(gate['to'], f.players[0]['ride']['z'])

    def test_every_road_on_every_map_can_be_ridden(self):
        f = horse()
        for z in range(OUTDOORS):
            for n, g in enumerate(GATES[z]):
                if g['kind'] != 'gate' or not f.steed_country(0, z) or not f.steed_country(0, g['to']) or {z, g['to']} & f.roadworks:
                    continue
                put(f, 0, z, g['x'], g['y'])
                put(f, 1, z, g['x'], g['y'])
                f.players[0].pop('moor', None)
                f.sky = '晴'
                up(f)
                f.act(0, 'interact', n)
                self.assertTrue(run(f, 5, until=lambda: f.players[0]['region'] == g['to']), (REGION_IDS[z], g['name'], f.notices[0]))
                f.panel[0] = None
                f.players[0].pop('ride', None), f.players[1].pop('ride', None)

    def test_a_closed_story_road_stays_closed(self):
        f = horse(z=Z('tide_town'), at=(33, 24))
        f.tide_story['active'] = True
        r = up(f)
        shut = next((n, g) for n, g in enumerate(GATES[TOWN]) if g['kind'] == 'gate' and not f.gate_open(TOWN, g['to']))
        f.act(0, 'interact', shut[0])
        run(f, 6)
        self.assertEqual(TOWN, f.players[0]['region'])
        self.assertTrue(clear(r['at'], TOWN, f.walls(0, TOWN)))

    def test_things_done_on_foot(self):
        cases = {'sneak': (None, lambda f: f.players[0]['sneak']),
                 'site': ('farm_well', lambda f: f.panel[0]),
                 'interact': ({'play': 'none'}, lambda f: True)}
        for action, (value, done) in cases.items():
            f = horse(at=(21, 31))
            up(f)
            f.act(0, action, value)
            self.assertTrue(run(f, 5, until=lambda: not f.players[0].get('ride') and done(f)), action)

    def test_a_far_away_neighbour_is_ridden_to_then_spoken_to(self):
        f = horse(at=(18, 38))
        r = up(f)
        f.act(0, 'site', 'farm_dog')
        run(f, 1.2)
        self.assertGreater(r['v'], 60)
        self.assertTrue(run(f, 14, until=lambda: f.panel[0]))
        self.assertEqual('farm_dog', f.panel[0][0])
        run(f, 1)
        self.assertIsNone(f.players[0].get('ride'))
        # getting off did not close the talk that just opened
        self.assertEqual('farm_dog', f.panel[0][0])

    def test_a_panel_a_fight_and_a_teleport(self):
        f = horse()
        up(f)
        f.tide_open(0, 'farm_well')
        run(f, 1)
        self.assertIsNone(f.players[0].get('ride'))
        self.assertTrue(f.panel[0])
        f = horse(z=MEADOW, at=(26, 11))
        r = up(f)
        m = f.spawn(MEADOW, [r['at'][0]+30, r['at'][1]], 'hoppip')
        m.update(key='hoppip', level=3)
        f.grace[:] = [0, 0]
        f.engage(0, m)
        self.assertTrue(f.fights[0])
        f.tick(.05)
        self.assertIsNone(f.players[0].get('ride'))
        self.assertIsNone(f.players[1].get('ride'))
        self.assertTrue(clear(f.players[0]['pos'], MEADOW))
        f = horse()
        up(f)
        f.players[0].update(region=TOWN, pos=center(33, 24))
        f.tick(.05)
        self.assertIsNone(f.players[0].get('ride'))
        self.assertEqual(center(33, 24), f.players[0]['pos'])

    def test_not_indoors_not_in_the_burning_village_not_in_the_fog(self):
        f = horse()
        f.flags.clear()
        for z, at in ((GYM, (12, 18)), (BAY, (32, 24))):
            put(f, 0, z, *at)
            self.assertNotIn(['on', 'land'], does(f), REGION_IDS[z])
        f.tide_story['active'] = True
        from stories.fog import START
        f.flags[START] = '1'
        put(f, 0, WOODS, *sign_landing(WOODS))
        self.assertNotIn(['on', 'land'], does(f))

    def test_boxed_or_released_on_its_back(self):
        f = horse(solo=False)
        r = up(f)
        at = list(r['at'])
        f.party[0].remove(r['n'])
        f.tick(.05)
        self.assertIsNone(f.players[0].get('ride'))
        self.assertLess(math.dist(at, f.players[0]['pos']), 30)
        self.assertIn('下了马', f.notices[0][1])

    def test_a_dropped_player_does_not_leave_a_horse_running(self):
        f = horse(solo=False)
        r = up(f)
        run(f, 1, axis=(-1, 0))
        f.offline[0] = True
        f.act(0, 'move', center(10, 23))
        run(f, 1.5)
        # it waits on the spot, and riding goes on afterwards
        self.assertEqual(('ride', 0), (r['ph'], r['v']))
        self.assertTrue(clear(f.players[0]['pos'], RANCH, f.walls(0, RANCH)), r)
        x = r['at'][0]
        f.offline[0] = False
        run(f, 1, axis=(1, 0))
        self.assertGreater(r['at'][0], x+30)


class Together(unittest.TestCase):
    def pair(self):
        f = horse(solo=False, at=(26, 37))
        put(f, 1, RANCH, 26, 39)
        r = up(f)
        self.assertIn(['join', ''], does(f, 1))
        f.act(1, 'interact', {'ride': 'join'})
        run(f, 1.5)
        self.assertEqual('ride', f.players[1]['ride']['ph'])
        return f, r

    def test_the_back_rider_warps_or_stays_on(self):
        """The back seat warps: if possible only they leave and the front seat rides on; otherwise
        they stay seated.
        """
        sx, sy = sign_center(RANCH)
        gone = 0
        for dx in range(-40, 41, 16):
            for dy in range(-40, 41, 16):
                f = self.pair()
                if isinstance(f, tuple):
                    f = f[0]
                f.story_regions = lambda: set(range(OUTDOORS))
                at = [sx+dx, sy+dy]
                if not clear(at, RANCH, f.walls(0, RANCH)) or cell(at) not in f.dry_land(0, RANCH):
                    continue
                f.signs[1] |= {RANCH, MEADOW}
                for q in f.players:
                    q['pos'] = list(at)
                    q['ride']['at'] = list(at)
                self.assertEqual(1, f.players[1]['ride']['seat'])
                ok = f.warp_refusal(1, MEADOW) is None
                f.act(1, 'warp', MEADOW)
                run(f, 1.5)
                self.assertEqual(MEADOW if ok else RANCH, f.players[1]['region'])
                self.assertEqual(ok, not f.players[1].get('ride'))
                self.assertEqual(ok, not f.players[0].get('ride'))  # both go
                gone += ok
        self.assertGreater(gone, 3)

    def test_front_steers_back_waves_and_throws(self):
        f, r = self.pair()
        x = r['at'][0]
        run(f, .6, i=1, axis=(1, 0))
        self.assertEqual(x, r['at'][0])
        run(f, .9, axis=(-1, 0))
        self.assertLess(r['at'][0], x-30)
        self.assertEqual(r['at'], f.players[1]['pos'])
        self.assertIn(['wave', ''], does(f, 1))
        f.act(1, 'interact', {'ride': 'wave'})
        self.assertEqual('wave', f.players[1]['ride']['act'][1])
        run(f, 1.5)
        m = f.spawn(RANCH, [r['at'][0]+40, r['at'][1]], 'mareep')
        m.update(key='mareep', level=3, down=f.now+20, beaten=1)
        f.act(1, 'throw', m['id'])
        self.assertIsNotNone(f.players[1].get('ride'))

    def test_the_back_rider_leaves_alone_and_the_front_takes_both(self):
        f, r = self.pair()
        f.act(1, 'sneak', None)
        run(f, .8)
        self.assertIsNone(f.players[1].get('ride'))
        self.assertTrue(f.players[1]['sneak'])
        self.assertIsNotNone(f.players[0].get('ride'))
        f, r = self.pair()
        off(f)
        self.assertIsNone(f.players[1].get('ride'))
        self.assertGreater(math.dist(f.players[0]['pos'], f.players[1]['pos']), 14)

    def test_changing_seats_on_land(self):
        f, r = self.pair()
        self.assertIn(['swap', ''], does(f, 1))
        self.assertNotIn(['swap', ''], does(f, 0))
        f.act(1, 'interact', {'ride': 'swap'})
        self.assertIs(r, f.players[1]['ride'])
        self.assertEqual([1, 0], [p['ride']['seat'] for p in f.players])
        x = r['at'][0]
        n = r['n']
        run(f, 3, i=1, axis=(-1, 0))
        self.assertLess(r['at'][0], x-100)
        run(f, 3, i=1, axis=(1, 0))
        self.assertGreater(f.books[0][n].get('ridden', 0), 0)  # counted for its owner
        run(f, 2)
        off(f, 1)
        self.assertIsNone(f.players[0].get('ride'))
        self.assertEqual('rapidash', f.players[0]['moor']['form'])

    def test_the_friend_rides_through_the_road_too(self):
        f, r = self.pair()
        gate = next(n for n, g in enumerate(GATES[RANCH]) if (g['x'], g['y']) == (32, 43))
        to = GATES[RANCH][gate]['to']
        f.act(0, 'interact', gate)
        run(f, 8, until=lambda: f.players[0]['region'] == to)
        self.assertEqual([to, to], [p['region'] for p in f.players])
        self.assertEqual([to, to], [p['ride']['z'] for p in f.players])
        self.assertIn(to, f.visited[1])

    def test_the_friend_takes_over_when_the_front_drops_out(self):
        f, r = self.pair()
        f.offline[0] = True
        x = r['at'][0]
        run(f, 1, i=1, axis=(-1, 0))
        self.assertLess(r['at'][0], x-30)

    def test_each_on_their_own(self):
        f = horse(solo=False, at=(26, 34))
        steed(f, 1)
        put(f, 1, RANCH, 26, 40)
        up(f)
        up(f, 1)
        run(f, .8, axis=(-1, 0))
        self.assertGreater(math.dist(f.players[0]['pos'], f.players[1]['pos']), 40)
        self.assertEqual([0, 0], [p['ride']['seat'] for p in f.players])


class Lesson(unittest.TestCase):
    def start(self, solo=True, won=(0, 1)):
        f = field(solo, None)
        for i in won:
            f.seen[i]['wind'] = '胜利'
        put(f, 0, RANCH, 27, 32)
        put(f, 1, RANCH, 28, 33)
        f.grace[:] = [f.now+9999]*2
        return f

    def ids(self, f, i=0):
        return {s['id'] for s in f.spots_for(i, RANCH)} & reins_story.STORY

    def talk(self, f, key=TEACHER, cmd='ride', i=0):
        f.inspect(i, key)
        point = f.actions(i)
        if cmd:
            self.assertIn(cmd, [b[0] for b in point['buttons']])
            f.resolve(i, [point['ticket'], cmd])
        return point

    def lap(self, f, i=0):
        r = f.players[i]['ride']
        for goal, near in ((FLAGS[0], 40), (FLAGS[1], 40), ((26, 32), 60)):
            f.act(i, 'move', [round(v) for v in center(*goal)])
            self.assertTrue(run(f, 14, until=lambda: math.dist(r['at'], center(*goal)) < near), (goal, r))
            f.stop(i)
        run(f, 4)

    def test_the_borrowed_horse_refuses_the_track_too(self):
        f = self.start()
        self.talk(f)
        run(f, 3)
        track = next(n for n, row in enumerate(TRACKS) if RANCH in row[2:4])
        f.flags.update({row[0]: '通了' for row in TRACKS})
        f.story_regions = lambda: set(range(OUTDOORS))
        self.assertTrue(f.open_track(TRACKS[track][0]) and f.gate_open(RANCH, MEADOW))
        f.act(0, 'shortcut', track)
        run(f, 2)
        self.assertEqual(RANCH, f.players[0]['region'])
        self.assertTrue(f.players[0]['ride']['lent'])

    def test_a_rider_who_drops_out_gives_the_horse_back(self):
        f = self.start(solo=False)
        self.talk(f)
        run(f, 3)
        f.offline[0] = True
        f.stop(0)
        run(f, 30)
        self.assertFalse(f.players[0].get('ride'))
        put(f, 1, RANCH, 27, 32)
        self.talk(f, i=1)
        run(f, 3)
        self.assertTrue(f.players[1]['ride']['lent'])

    def test_whoever_comes_back_to_an_empty_stage_meets_her_anew(self):
        # Only the second trainer has won: while offline there is nobody she has a reason to wait for.
        f = self.start(solo=False, won=(1,))
        put(f, 1, GYM, 12, 5)
        run(f, 12)
        f.panel[1] = None
        self.assertNotEqual('away', f.gym_rooms[GYM].stage['state'])
        put(f, 1, GYM, 12, 18)
        f.offline[1] = True
        run(f, 3)
        self.assertEqual('away', f.gym_rooms[GYM].stage['state'])
        f.offline[1] = False
        run(f, 1)
        put(f, 1, GYM, 12, 5)
        run(f, 20)
        self.assertEqual('gym', f.suzuno)
        f.panel[1] = None
        put(f, 1, GYM, 12, 4)
        f.inspect(1, 'wind_rematch')
        self.assertTrue(f.panel[1])

    def test_only_after_the_badge(self):
        f = self.start(won=())
        self.assertEqual(set(), self.ids(f))
        f.seen[0]['wind'] = '胜利'
        self.assertEqual(reins_story.STORY, self.ids(f))
        f.tick(.05)
        self.assertIn('等你', f.notices[0][1])

    def test_a_lap_earns_the_reins(self):
        for solo in (True, False):
            f = self.start(solo)
            self.talk(f)
            run(f, 1.6)
            r = f.players[0]['ride']
            self.assertEqual(1, r['lent'])
            # ridden away, so no second one is drawn at its place
            self.assertNotIn(STEED, self.ids(f))
            if not solo:
                # The friend beside sets off at the same time, on a horse of their own.
                self.assertEqual((0, 1), (f.players[1]['ride']['seat'], f.players[1]['ride']['lent']))
                self.assertNotEqual(r['at'], f.players[1]['ride']['at'])
                self.assertIsNone(f.join_offer(1))
            self.lap(f)
            self.assertGreaterEqual(r['jumps'], 1)
            if not solo:
                # Watching teaches nothing: the reins are for the one who rode.
                self.assertNotIn('reins', f.seen[1])
                self.lap(f, 1)
            for i in ((0,) if solo else (0, 1)):
                self.assertIn('reins', f.seen[i])
                self.assertIsNone(f.players[i].get('ride'))
                point = f.actions(i)
                self.assertEqual(TEACHER, point['id'])
                self.assertIn('缰绳', point['text'])
                self.assertTrue(f.keepsake(i, 'reins'))
            if not solo:
                # There is one set of her grandfather's; whoever comes second gets one she made.
                first, second = f.reins_panel(0, TEACHER, 1)['text'], f.reins_panel(1, TEACHER, 1)['text']
                self.assertIn('我爷爷打的', first)
                self.assertIn('我自己打的', second)
                self.assertNotIn('我爷爷打的', second)
                self.assertNotEqual(*(f.seen[i]['reins'] for i in (0, 1)))
                self.assertEqual([True, 'own'], [f.view(i)['trip']['reins'] for i in (0, 1)])
            f.panel[:] = [None, None]
            f.reins_give(0)
            self.assertIsNone(f.panel[0])  # only once
            run(f, 24)
            self.assertIn(STEED, self.ids(f))
            self.assertIn(TEACHER, self.ids(f))  # she is still watching nearby
            f.players[0]['region'] = TOWN
            f.tick(.05)
            put(f, 0, RANCH, 27, 32)
            # on the next visit she is back at the gym and the horse is still there
            self.assertEqual({STEED}, self.ids(f))
            put(f, 0, RANCH, 24, 33)
            self.talk(f, STEED)
            run(f, 1.6)
            self.assertEqual(4, f.players[0]['ride']['lent'])

    def test_stopping_halfway_and_starting_again(self):
        f = self.start()
        self.talk(f)
        run(f, 1.6)
        run(f, 1, axis=(0, 1))
        off(f)
        self.assertNotIn('reins', f.seen[0])
        run(f, 25)
        self.assertEqual(reins_story.STORY, self.ids(f))
        put(f, 0, RANCH, 27, 32)
        self.talk(f)
        run(f, 1.6)
        self.assertEqual(1, f.players[0]['ride']['lent'])

    def test_on_the_course_only_the_horse_counts(self):
        f = self.start(solo=False)
        self.talk(f)
        run(f, 1.6)
        r = f.players[0]['ride']
        door = next(n for n, g in enumerate(GATES[RANCH]) if g['kind'] != 'gate')
        for act in (('interact', door), ('interact', [20, 32]), ('site', 'farm_wool2'), ('sign', RANCH),
                    ('challenge', 1), ('throw', 1), ('approach', 1), ('interact', {'play': 'ranch_wall'})):
            f.act(0, *act)
            run(f, .3)
            self.assertEqual(('ride', RANCH, 1), (r['ph'], f.players[0]['region'], f.players[0]['ride']['lent']), act)
            self.assertFalse(f.fights[0] or f.panel[0] or f.paths[0], act)
        self.assertIn('跑完这一圈', ''.join(n[1] for n in f.notices if n))
        self.assertTrue(f.left_alone(0) and f.left_alone(1))
        off(f)
        self.assertFalse(f.players[0].get('ride'))

    def test_wild_ones_make_way_for_the_course(self):
        f = self.start()
        self.talk(f)
        run(f, 1.6)
        at = f.players[0]['ride']['at'] = f.players[0]['pos'] = center(14, 32)  # out on the grass
        m = next(m for m in f.local[RANCH].values() if not m.get('water'))
        m['pos'] = [at[0]-40, at[1]]
        m['home'] = list(m['pos'])
        m.update(next=f.now+9, until=0, down=0)
        far = math.dist(m['pos'], at)
        run(f, .6)
        self.assertGreater(math.dist(m['pos'], at), far+20)

    def test_a_broken_round_is_named_and_the_next_talk_is_short(self):
        f = self.start()
        first = self.talk(f)
        run(f, 1.6)
        f.notices[0] = None
        off(f)
        run(f, 1)
        self.assertIn('没跑完', f.notices[0][1])
        self.assertNotIn('reins', f.seen[0])
        run(f, 25)
        put(f, 0, RANCH, 27, 32)
        again = self.talk(f)
        self.assertNotEqual(first['text'], again['text'])
        self.assertIn('再来一圈', again['text'])
        run(f, 1.6)
        self.assertEqual(1, f.players[0]['ride']['lent'])

    def test_a_round_ended_by_closing_the_game_is_named_once(self):
        def riding(f):
            f.seen[0]['reins_out'] = 1
            f.players[0].pop('ride', None)
        _, f = Saves.reload(self, riding)
        f.grace[:] = [f.now+9999]*2
        f.notices[0] = None
        run(f, 1)
        self.assertIn('没跑完', f.notices[0][1])
        f.notices[0] = None
        run(f, 1)
        self.assertNotIn('没跑完', str(f.notices[0]))

    def test_on_the_course_the_big_key_does_not_let_one_down(self):
        f = self.start()
        self.talk(f)
        run(f, 1.6)
        still = f.steed_do(0)
        f.players[0]['ride']['v'] = 150
        Client.setUpClass()
        r = Client('node').node('''const go=d=>{ const r={primary:null,chip:null}, got=M.pickRide(r,M.offers(index,{trip:{mount:{do:d}}}),null,false,1e9).map(([k,o])=>[k,o.what]); return [r.primary,r.chip,got] }
          out(['''+'go(%s),go(%s)])' % (json.dumps(still), json.dumps(f.steed_do(0))))
        self.assertEqual(['ride', 'rideSide', [['rideMain', 'pet'], ['rideSide', 'off']]], r[0])
        self.assertEqual([None, 'rideSide', [['rideSide', 'off']]], r[1])

    def test_a_flag_counts_when_galloping_past(self):
        f = self.start()
        self.talk(f)
        run(f, 1.6)
        r = f.players[0]['ride']
        x, y = center(*FLAGS[0])
        r['at'], f.players[0]['pos'] = [x+36, y-36], [x+36, y-36]  # a cell and a half to the side
        run(f, .1)
        self.assertEqual(2, r['lent'])

    def test_the_arrow_never_points_into_the_wall(self):
        way = reins_story.public()
        for a, b in ((reins_story.HOME, way['over']), (FLAGS[0], way['round']), (way['round'], FLAGS[1])):
            a, b = (center(*p) if max(p) < 64 else p for p in (a, b))
            for k in range(41):
                x, y = (int((a[n]+(b[n]-a[n])*k/40)//24) for n in (0, 1))
                self.assertTrue(MAPS[RANCH]['rows'][y][x] in PASSABLE or (x, y) in JUMPS[RANCH], (x, y))

    def test_the_arrow_lies_on_nobody(self):
        out = subprocess.run(['node', '--input-type=module', '-e', f'''
          const {{ arrowSide }} = await import({json.dumps((Path(__file__).parents[1] / 'web/steeds.js').as_uri())}), at = (x, bodies) => arrowSide(1, Math.PI, x, 400, bodies)
          const free = at(700, []), near = at(700, [[644, 392]]), on = [702, 698, 704].map(x => at(x, [[644, 392]])), gone = at(700, [[400, 392]])
          console.log(JSON.stringify([free, near, on, gone]))'''], capture_output=True, text=True, timeout=60)
        self.assertEqual('', out.stderr)
        free, near, on, gone = json.loads(out.stdout)
        self.assertEqual((math.pi, math.pi), (free, gone))
        self.assertNotEqual(math.pi, near)
        self.assertEqual([near]*3, on)  # it does not jump about
        u, v = 700+math.cos(near)*56, 376+math.sin(near)*52
        self.assertTrue(abs(u-644) > 26 or not 338 <= v <= 404)

    def test_the_borrowed_horse_stays_on_the_ranch(self):
        f = self.start()
        self.talk(f)
        run(f, 1.6)
        gate = next(n for n, g in enumerate(GATES[RANCH]) if (g['x'], g['y']) == (32, 43))
        f.act(0, 'interact', gate)
        run(f, 5)
        self.assertEqual(RANCH, f.players[0]['region'])
        self.assertIn('不肯走远', f.notices[0][1])

    def test_a_friend_who_comes_later_gets_the_second_horse(self):
        f = self.start(False)
        put(f, 1, RANCH, 40, 40)
        self.talk(f)
        run(f, 1.6)
        self.assertIsNone(f.players[1].get('ride'))
        run(f, 1, axis=(-1, 0))
        put(f, 1, RANCH, 27, 32)
        self.assertIn('还有一匹', self.talk(f, i=1)['text'])
        run(f, 1.6)
        self.assertEqual([1, 1], [p['ride']['lent'] for p in f.players])

    def shared(self, presser, change=None):
        """The lesson out of a talk both read; change happens before the answer. The field, and the
        words and the button that were on the screen."""
        f = self.start(False)
        f.act(presser, 'site', TEACHER)
        run(f, 3, until=lambda: all(f.panel))
        if change:
            change(f)
            run(f, .1)
        point = f.actions(presser)
        f.act(presser, 'resolve', [point['ticket'], 'ride'])
        run(f, 1.6)
        return f, point['text'], dict(point['buttons'])['ride']

    def test_out_of_a_talk_both_read_each_gets_a_horse(self):
        for opener in (0, 1):
            for presser in (0, 1):
                f = self.start(False)
                f.act(opener, 'site', TEACHER)
                run(f, 3, until=lambda: all(f.panel))
                self.assertEqual(opener, f.listen[1-opener])
                self.assertIn('两匹马', f.point_of(presser)['text'])
                f.act(presser, 'resolve', [f.panel[presser][1], 'ride'])
                run(f, 1.6)
                self.assertEqual([(1, 0)]*2, [(p['ride']['lent'], p['ride']['seat']) for p in f.players])
                self.assertEqual([None, None], f.panel)
                for i in (0, 1):
                    self.lap(f, i)
                self.assertTrue(all('reins' in row for row in f.seen))

    def test_the_words_count_as_many_horses_as_set_off(self):
        def gone(f):
            f.offline[1] = True

        def far(f):
            put(f, 1, RANCH, 50, 36)

        def town(f):
            f.panel[1] = None
            f.players[1].update(region=TOWN)

        def fighting(f):
            f.panel[1] = None
            f.players[1]['battling'] = True

        def reading(f):
            f.panel[1] = ('farm_weaver', 999)
        for change in (gone, far, town, fighting, reading):
            f, text, label = self.shared(0, change)
            self.assertEqual(('骑上去试试', False), (label, '两匹马' in text), change.__name__)
            self.assertTrue(f.players[0]['ride']['lent'])
            self.assertFalse(f.players[1].get('ride'), change.__name__)

    def test_a_friend_who_can_ride_already_sits_behind_the_pupil(self):
        f = self.start(False)
        f.seen[1]['reins'] = '收到了'
        self.talk(f)
        run(f, 1.6)
        self.assertIsNone(f.players[1].get('ride'))
        put(f, 1, RANCH, 27, 33)  # between the teacher and the horse, which comes out beside her
        self.assertEqual([], f.reins_panel(1, STEED, 1)['buttons'])
        f.reins_resolve(1, TEACHER, 'ride')
        self.assertIsNone(f.players[1].get('ride'))
        self.assertEqual(0, f.join_offer(1))
        f.act(1, 'interact', {'ride': 'join'})
        run(f, 1.5)
        self.assertFalse(f.swap_offer(1))

    def test_nobody_gets_off_in_the_friends_horse(self):
        """Two horses side by side, both riders at once or one after the other."""
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (2, 0), (0, 2)):
            for wait in (0, .1, 2):
                f = field(False, None)
                f.grace[:] = [f.now+9999]*2
                for i, q in enumerate(((33, 30), (33+dx, 30+dy))):
                    steed(f, i)
                    put(f, i, MEADOW, *q)
                for i in (0, 1):
                    f.act(i, 'interact', {'ride': 'on', 'id': 'land'})
                run(f, 2)
                for i in (0, 1):
                    self.assertTrue(f.players[i].get('ride'))
                    f.act(i, 'interact', {'ride': 'off'})
                    run(f, wait)
                run(f, 2)
                for p in f.players:
                    self.assertIsNone(p.get('ride'))
                    for q in f.players:
                        self.assertGreater(math.dist(p['pos'], q['moor']['at']), 12, (dx, dy, wait))

    def test_two_riders_stop_left_and_right_of_her(self):
        """From every side, together and one after the other; they get off side by side, with nobody
        in front of anybody, and stay like that while they read."""
        her = center(26, 32)
        for starts in (((20, 36), (21, 37)), ((30, 32), (31, 33)), ((26, 36), (26, 37)), ((26, 28), (27, 28))):
            for late in (0, 1.5):
                f = self.start(False)
                for i, q in enumerate(starts):
                    put(f, i, RANCH, *q)
                    f.steed_mount(i, 'rapidash', None, None, center(*q), 3)
                run(f, 2)
                near = [False, False]
                for n in range(150):
                    for i, p in enumerate(f.players):
                        r = p.get('ride')
                        if near[i] or not r or r['ph'] != 'ride' or n*.075 < late*i:
                            continue
                        u, v = her[0]-r['at'][0], her[1]-r['at'][1]
                        far = math.hypot(u, v)
                        near[i] = far < 60
                        f.act(i, 'axis', [0, 0] if near[i] else [u/far, v/far])
                    run(f, .075)
                a, b = (p['pos'] for p in f.players)
                with self.subTest(starts=starts, late=late):
                    self.assertEqual([None, None], [p.get('ride') for p in f.players])
                    self.assertTrue(all('reins' in s for s in f.seen))
                    self.assertLess((a[0]-her[0])*(b[0]-her[0]), 0, (a, b))
                    for i, q in enumerate((a, b)):
                        self.assertFalse(f.inside(i), q)
                        self.assertLess(math.dist(q, her), 60)

    def test_the_friend_without_the_badge_sees_nobody(self):
        f = self.start(False, won=(0,))
        self.assertEqual((reins_story.STORY, set()), (self.ids(f, 0), self.ids(f, 1)))

    def places(self, f):
        """Where Suzuno is to be seen: in the yard, on her way, on the stage of the gym."""
        room = f.gym_rooms.get(GYM)
        yard = any(s['id'] == TEACHER for i in (0, 1) for s in f.spots_for(i, RANCH))
        stage = bool(room and room.seats() and room.stage['state'] != 'away')
        return [yard, bool(f.suzuno_way), stage]

    def follow(self, f, seconds, until):
        for _ in range(int(seconds/DT)):
            f.tick(DT)
            self.assertLessEqual(sum(self.places(f)), 1)
            if until():
                return True
        return False

    def test_she_is_in_one_place_at_a_time(self):
        f = self.start(False)
        run(f, .2)
        self.assertEqual([True, False, False], self.places(f))
        put(f, 1, GYM, 12, 5)
        run(f, DT*2)
        self.assertEqual([False, True, False], self.places(f))
        self.assertIn('擂台', f.notices[0][1])
        f.panel[1] = None
        f.inspect(1, 'wind_rematch')  # nobody there to fight yet
        self.assertIsNone(f.panel[1])
        self.assertIn('铃野', f.notices[1][1])
        self.assertTrue(self.follow(f, 20, lambda: self.places(f)[2]))
        f.inspect(1, 'wind_rematch')
        self.assertEqual('wind_rematch', f.panel[1][0])
        f.panel[1] = None
        put(f, 1, RANCH, 24, 13)
        self.assertTrue(self.follow(f, 20, lambda: self.places(f)[0]))
        self.assertEqual('yard', f.suzuno)

    def test_a_visitor_of_the_gym_waits_for_the_lesson_but_not_for_ever(self):
        f = self.start(False)
        put(f, 1, RANCH, 40, 40)
        self.talk(f)
        run(f, 1.6)
        self.assertEqual(1, f.players[0]['ride']['lent'])
        put(f, 1, GYM, 12, 5)
        self.follow(f, 3, lambda: False)
        self.assertEqual([True, False, False], self.places(f))
        self.assertIn('教人骑马', f.notices[1][1])
        self.assertTrue(self.follow(f, reins_story.LESSON+20, lambda: self.places(f)[2]))
        f.players[0]['ride']['lent'] = 3  # back with her horse while she is away: no reins yet
        f.players[0]['ride'].update(at=list(center(26, 33)), v=0)
        f.steed_reared[0] = -9
        run(f, .2)
        self.assertNotIn('reins', f.seen[0])
        put(f, 1, RANCH, 24, 13)
        self.assertTrue(self.follow(f, 20, lambda: 'reins' in f.seen[0]))

    def test_a_friend_who_idles_in_the_gym_does_not_keep_her(self):
        for spot in ((12, 5), (12, 18)):
            f = self.start(False)
            put(f, 1, GYM, 12, 5)
            self.assertTrue(self.follow(f, 12, lambda: self.places(f)[2]))
            put(f, 1, GYM, *spot)
            self.assertTrue(self.follow(f, 25, lambda: self.places(f)[0]))
            self.assertIn('再到擂台边', f.notices[1][1])
            self.assertFalse(self.follow(f, 60, lambda: not self.places(f)[0]))
            put(f, 1, GYM, 12, 18)
            f.tick(DT)
            put(f, 1, GYM, 12, 5)  # steps up again
            self.assertTrue(self.follow(f, 40, lambda: self.places(f)[2]))

    def test_the_two_take_turns_with_her(self):
        f = self.start(False)
        put(f, 1, GYM, 12, 5)
        self.assertTrue(self.follow(f, 12, lambda: self.places(f)[2]))
        run(f, .5)
        f.act(1, 'dismiss', None)  # what she says about the wind
        self.assertTrue(self.follow(f, 25, lambda: self.places(f)[0]))
        f.inspect(1, 'wind_rematch')  # at once again: the yard comes first
        self.assertIn('刚回马场', f.notices[1][1])
        self.assertFalse(self.follow(f, reins_story.TURN-2, lambda: not self.places(f)[0]))
        self.assertTrue(self.follow(f, 15, lambda: self.places(f)[2]))
        # An open challenge that nobody answers does not hold her either.
        f.inspect(1, 'wind_rematch')
        self.assertTrue(self.follow(f, reins_story.PATIENCE+15, lambda: self.places(f)[0]))
        self.assertIsNone(f.panel[1])

    def test_she_does_not_leave_her_own_battle(self):
        f = self.start(False)
        put(f, 1, GYM, 12, 5)
        self.assertTrue(self.follow(f, 12, lambda: self.places(f)[2]))
        f.inspect(1, 'wind_rematch')
        f.resolve(1, [f.actions(1)['ticket'], 'fight'])
        self.assertTrue(f.fights[1])
        for off in (DT, 8):
            f.offline[1] = True
            self.assertFalse(self.follow(f, off, lambda: self.places(f)[0] or f.suzuno_way))
            f.offline[1] = False
            self.assertFalse(self.follow(f, 2, lambda: self.places(f)[0] or f.suzuno_way))
        f.finish_trial(f.fights[1], 'A')
        f.act(1, 'ok', None)
        self.assertTrue(self.follow(f, 3, lambda: self.places(f)[2]))
        self.assertTrue(self.follow(f, 40, lambda: self.places(f)[0]))

    def test_both_sides_are_told_once(self):
        f = self.start(False)
        put(f, 1, RANCH, 40, 40)
        self.talk(f)
        run(f, 1.6)
        put(f, 1, GYM, 12, 5)
        heard, last = [[], []], list(f.notices)
        def listens():
            for i in (0, 1):
                if f.notices[i] is not last[i]:
                    last[i] = f.notices[i]
                    heard[i].append(str(f.notices[i][1]))
            return self.places(f)[2]
        self.assertTrue(self.follow(f, reins_story.LESSON+20, listens))
        self.assertEqual(['最多等一分半', '马上就到'], [next(k for k in ('最多等一分半', '马上就到') if k in t) for t in heard[1]])
        self.assertEqual(1, sum('再过一会儿' in t for t in heard[0]))
        self.assertEqual(1, sum('先跑过去' in t for t in heard[0]))

    def test_nobody_waits_when_nobody_sees_her_go(self):
        f = self.start()
        put(f, 0, GYM, 12, 5)
        self.assertTrue(self.follow(f, .5, lambda: self.places(f)[2]))
        put(f, 0, TOWN, 26, 16)
        run(f, .2)
        self.assertEqual('yard', f.suzuno)
        f = self.start(False)
        put(f, 1, GYM, 12, 5)
        self.assertTrue(self.follow(f, 20, lambda: self.places(f)[2]))
        f.offline[1] = True  # dropped out in there: she goes back
        self.assertTrue(self.follow(f, 20, lambda: self.places(f)[0]))

    def test_saves_from_before_still_meet_her(self):
        """A save with an earlier gym win has none of these records; she is there after loading."""
        with tempfile.TemporaryDirectory() as folder:
            r = saved_room(Path(folder))
            f = r.game.field
            f.tide_story['active'] = False
            f.panel[:] = [None, None]
            f.seen[0]['wind'] = '胜利'
            put(f, 0, RANCH, 27, 32)
            r.save()
            back = restored(r.path).game.field
            self.assertEqual(reins_story.STORY, self.ids(back))
            back.seen[0]['reins'] = '收到了'
            self.assertTrue(back.reins_view(0)['reins'])


class Client(unittest.TestCase):
    """Texts and keys of the client: run mounts.js and steeds.js directly, without a browser."""
    @classmethod
    def setUpClass(cls):
        cls.index = dict(mounts=public(), forms=dict(rapidash='烈焰马', ponyta='小火马', lapras='拉普拉斯', gyarados='暴鲤龙', magikarp='鲤鱼王', pidgey='波波'))

    def node(self, code):
        web = Path(__file__).resolve().parents[1]/'web'
        head = "const M=await import(%s),S=await import(%s),index=%s;const out=v=>console.log(JSON.stringify(v));\n" % (
            json.dumps((web/'mounts.js').as_uri()), json.dumps((web/'steeds.js').as_uri()), json.dumps(self.index))
        r = subprocess.run(['node', '--input-type=module', '-e', head+code], capture_output=True, text=True, timeout=60)
        self.assertEqual('', r.stderr[-1500:])
        return json.loads(r.stdout)

    def test_partner_page_words(self):
        r = self.node("""out(['rapidash','rapidash','ponyta','pidgey','lapras'].map((form,n)=>M.rideLine(index,{form,walked:n?0:999,bond:form==='lapras'})))""")
        self.assertIn('可骑乘 · 陆地', r[0])
        self.assertIn('rideMark land', r[0])
        self.assertIn('可骑乘 · 陆地', r[1])
        self.assertIn('再一起走一段路', r[1])
        self.assertIn('进化成烈焰马以后可以骑', r[2])
        self.assertEqual('', r[3])
        self.assertIn('可骑乘 · 水面', r[4])

    def test_marks_in_the_lists_and_the_album(self):
        r = self.node("""out([M.rideBadge(index,{form:'rapidash',walked:999}),M.rideBadge(index,{form:'rapidash'}),M.rideBadge(index,{form:'ponyta'}),M.albumMark(index,'烈焰马'),M.albumMark(index,'小火马'),M.albumMark(null,'烈焰马')])""")
        self.assertIn('land', r[0])
        self.assertIn('wait', r[1])
        self.assertEqual('', r[2])
        self.assertIn('可骑乘 · 陆地', r[3])
        self.assertEqual(['', ''], r[4:])

    def test_the_notebook_page(self):
        r = self.node("""const body={},pic=f=>'<'+f+'>'
          const page=(book,trip={})=>{ M.ridesPage(body,index,book,trip,pic); return body.innerHTML }
          out([page([]),page([{form:'rapidash',walked:999,ridden:320,level:30},{form:'lapras',level:20,walked:20}],{reins:true}),page([{form:'rapidash',ridden:50,released:1,level:9}]),
            M.ridesKey(index,[{form:'rapidash',walked:3}],{}),M.ridesKey(index,[{form:'rapidash',walked:4}],{}),page([],{reins:'own'})])""")
        self.assertIn('她爷爷打的', r[1])
        self.assertIn('她自己打的', r[5])
        self.assertNotIn('爷爷', r[5])
        self.assertNotIn('烈焰马', r[0])  # never ridden, so nothing is given away
        self.assertEqual(3, r[0].count('？？？'))
        self.assertIn('一起跑过 320 步', r[1])
        self.assertIn('铃野的缰绳', r[1])
        self.assertIn('再一起走 %d 步' % (NEED-20), r[1])
        self.assertIn('一起跑过 50 步', r[2])  # released, but the distance walked is remembered
        self.assertNotEqual(r[3], r[4])

    def test_the_button_does_not_jump_out_or_push_others_away(self):
        r = self.node("""const scene=d=>({trip:{mount:{do:d}}}), on=M.offers(index,scene([['on','land','rapidash']])), off=M.offers(index,scene([['off','','land'],['pet','','rapidash']]))
          const go=(p,c,list,kind,busy,now)=>{ const r={primary:p,chip:c}, got=M.pickRide(r,list,kind,busy,now).map(([k,o])=>[k,o.label]); return [r.primary,r.chip,got] }
          out([on[0].value,go(null,null,on,null,true,1000),go(null,null,on,null,false,1200),go(null,null,on,null,false,1500),go('interact',null,on,'fish',true,2000),go('interact','duel',on,'talk',true,2100),
            go(null,null,off,null,false,3000),go('interact',null,off,'door',true,3100),go('interact','challenge',off,null,true,3200),go('challenge','throw',off,null,true,3300),go('throw','interact',off,'door',true,3400)])""")
        self.assertEqual({'ride': 'on', 'id': 'land'}, r[0])
        # right after a talk, pressing again does not get on the horse at once
        self.assertEqual([None, None, []], r[2])
        self.assertEqual(['ride', None, [['rideMain', '骑上烈焰马']]], r[3])
        # does not take the key from fishing
        self.assertEqual(['interact', 'rideSide', [['rideSide', '骑上烈焰马']]], r[4])
        # does not take the key from a battle invitation
        self.assertEqual(['interact', 'duel', []], r[5])
        self.assertEqual(['ride', 'rideSide', [['rideMain', '下马'], ['rideSide', '摸摸烈焰马']]], r[6])
        self.assertEqual(['interact', 'rideSide', [['rideSide', '下马']]], r[7])
        # with two other things nearby one can still get off
        self.assertEqual(['interact', 'rideSide', [['rideSide', '下马']]], r[8])
        # balls can be thrown while riding, and this key stays free for it; while a creature lies there,
        # getting off has the third key
        self.assertEqual(['challenge', 'throw', []], r[9])
        self.assertEqual(['throw', 'interact', [['rideSide', '下马']]], r[10])

    def test_who_walks_up_to_a_thing_at_the_shore_does_not_get_on(self):
        r = self.node("""const pick=(d,crowded,p=null)=>{ const r={primary:p,chip:null}; M.pickRide(r,M.offers(index,{trip:{mount:{do:d}}}),p&&'fish',!!p,1e9,crowded); return [r.primary,r.chip] }
          const on=[['on','','lapras']]
          out([pick(on,false),pick(on,true),pick(on,true,'interact'),pick([['off','','']],true)])""")
        self.assertEqual([['ride', None], [None, 'rideSide'], ['interact', 'rideSide'], ['ride', None]], r)

    def test_one_can_always_get_off_while_a_ball_can_be_thrown(self):
        # Whatever else is near: a door, the friend's battle, a partner that wants out of its ball.
        r = self.node("""const A=await import(%s), offs=M.offers(index,{trip:{mount:{do:[['wave','','land'],['off','','land']]}}}), res=[]
          for(const chip of [null,'interact','counter']) for(const joining of [false,true]) for(const ball of [null,['a','pichu',false]]) {
            const r={primary:'throw',chip}, got=M.pickRide(r,offs,'door',true,1000)
            A.ballChip(r,{ball}); A.joinFirst(r,joining)
            res.push([r.primary,[r.chip,r.extra].includes('rideSide'),!joining||r.chip==='join',got.map(([k,o])=>o.label)])}
          out(res)""" % json.dumps((Path(__file__).parents[1]/'web/actions.js').as_uri()))
        self.assertEqual([['throw', True, True, ['下马']]]*12, r)

    def test_the_horse_has_its_own_icons(self):
        r = self.node("""const pick=d=>M.pickRide({primary:null,chip:null},M.offers(index,{trip:{mount:{do:d}}}),null,false,1e9).map(([k,o])=>[o.label,o.icon,o.quiet])
          out([pick([['on','land','rapidash']]),pick([['join','','rapidash']]),pick([['wave','','land'],['off','','land']]),pick([['on','','lapras']]),pick([['off','','']])])""")
        self.assertEqual([[['骑上烈焰马', 'steed', True]], [['坐到后面', 'steed', False]], [['打招呼', 'wave', True], ['下马', 'down', True]],
                          [['骑上拉普拉斯', 'ride', False]], [['上岸', 'land', False]]], r)

    def test_seats_mirror_and_follow_the_body(self):
        r = self.node("""const q=[];for(let row=0;row<8;row++)for(let k=0;k<8;k++)for(const n of [0,1])q.push([row,k,n,S.seatAt(row,k,n),S.seatAt((8-row)%8,k,n)]);out(q)""")
        for row, k, n, (x, y), (u, v) in r:
            if row in (1, 2, 3, 5, 6, 7):
                self.assertAlmostEqual(-x, u)
                self.assertEqual(y, v)
            self.assertTrue(-24 < x < 24 and -75 < y < -10, (row, k, n, x, y))

    def test_hooves_know_the_ground(self):
        r = self.node("""const rows=['=.,+'], at=(x,look,sky)=>S.groundAt(rows,look,x*24+5,5,sky)
          out([at(0,{}),at(1,{}),at(2,{}),at(3,{}),at(1,{detail:'snow'}),at(0,{detail:'snow'}),at(1,{detail:'shells'}),at(0,{soil:'#a00'}),at(1,{},'小雨'),at(3,{},'雷雨'),at(9,{})])""")
        self.assertEqual(['dust', 'grass', 'tall', 'wood', 'snow', 'dust', 'sand', 'soil', 'wet', 'wood', 'grass'], r)


class Saves(unittest.TestCase):
    def reload(self, prepare, solo=False):
        with tempfile.TemporaryDirectory() as folder:
            r = saved_room(Path(folder))
            f = r.game.field
            r.game.solo = f.solo = solo
            f.tide_story['active'] = False
            f.panel[:] = [None, None]
            steed(f)
            put(f, 0, RANCH, 27, 34)
            put(f, 1, RANCH, 28, 34)
            f.grace[:] = [f.now+9999]*2
            up(f)
            prepare(f)
            r.save()
            return f, restored(r.path).game.field

    def test_riding_survives(self):
        old, new = self.reload(lambda f: run(f, .8, axis=(-1, 0)))
        r = new.players[0]['ride']
        self.assertEqual(('ride', 0, 'rapidash'), (r['ph'], r['v'], r['form']))
        self.assertLess(math.dist(r['at'], old.players[0]['ride']['at']), 1)
        run(new, 1, axis=(0, 1))
        self.assertGreater(new.players[0]['ride']['at'][1], r['from'][1] if 'from' in r else 0)

    def test_saved_in_mid_air_lands_on_the_far_side(self):
        def jump(f):
            r = f.players[0]['ride']
            self.assertTrue(run(f, 3, axis=(-1, 0), until=lambda: r.get('hop')))
            run(f, .15)
            self.assertFalse(clear(f.players[0]['pos'], RANCH))
        _, new = self.reload(jump)
        self.assertEqual(18, cell(new.players[0]['pos'])[0])
        self.assertTrue(clear(new.players[0]['pos'], RANCH))
        self.assertNotIn('hop', new.players[0]['ride'])

    def test_a_lent_or_broken_ride_puts_you_on_your_feet(self):
        def lent(f):
            f.players[0]['ride'].update(lent=2, n=None)
        def lost(f):
            f.party[0].remove(f.players[0]['ride']['n'])
        def bad(f):
            f.players[0]['ride']['hop'] = [1, 'x', 2]
            f.players[0]['ride']['at'] = [None, 4]
        for change in (lent, lost, bad):
            _, new = self.reload(change)
            self.assertIsNone(new.players[0].get('ride'), change.__name__)
            self.assertTrue(clear(new.players[0]['pos'], RANCH), change.__name__)

    def test_no_damaged_ride_keeps_the_room_from_opening(self):
        for key in ('hop', 'at', 'to', 'v', 'z', 'seat', 'form', 'n', 'of'):
            for bad in (7, 'x', True, {'a': 1}, [1], [None, 4], [1, 2, 3, 'x', 5, 6], 1e300, None):
                _, new = self.reload(lambda f: f.players[0]['ride'].update({key: bad}))
                p = new.players[0]
                self.assertTrue(clear(p['pos'], RANCH), (key, bad))
                run(new, .3, axis=(0, 1))

    def test_distance_and_reins_are_kept(self):
        def far(f):
            f.books[0][f.players[0]['ride']['n']]['ridden'] = 90
            f.seen[0]['reins'] = '收到了'
        _, new = self.reload(far)
        self.assertEqual(90, new.books[0][new.players[0]['ride']['n']]['ridden'])
        self.assertIn('reins', new.seen[0])


class PutElsewhere(unittest.TestCase):
    """Whatever moves a trainer moves the mount: it would carry them back (set_place)."""

    def test_the_little_train_pushes_a_rider_aside(self):
        from stories.maple_town import TOWN as MAPLE, WOOD
        from world import town_train
        for z in (MAPLE, WOOD):
            f = field()
            up_at(f, 0, z, [0, 0])
            car = lambda: (town_train.car(f.now, 0) if z == MAPLE else town_train.wood_cars(f.now)[0])[:2]
            f.now += 2
            f.players[0]['pos'] = f.players[0]['ride']['at'] = list(car())
            f.now -= 2
            near = 1e9
            for _ in range(80):
                f.tick(.05)
                near = min(near, math.dist(car(), f.players[0]['pos']))
            self.assertEqual('ride', f.players[0]['ride']['ph'])
            self.assertGreater(near, 10, z)

    def test_a_horse_is_not_put_where_it_cannot_be(self):
        f = field()
        up_at(f, 0, MEADOW, center(50, 25))
        wall = next(center(x, 0) for x in range(64) if not clear(center(x, 0), MEADOW))
        self.assertIs(False, f.set_place(0, wall))
        self.assertEqual([center(50, 25)]*2, [f.players[0]['pos'], f.players[0]['ride']['at']])

    def test_a_rider_makes_room_for_a_person_and_stays_there(self):
        f = field()
        girl = f.life.residents[5]
        girl.z = MEADOW
        girl.pos = center(46, 24)
        up_at(f, 0, MEADOW, girl.pos)
        f.set_apart(0)
        self.assertGreater(math.dist(girl.pos, f.players[0]['pos']), 14)
        girl_at = list(girl.pos)
        f.tick(.05)
        self.assertGreater(math.dist(girl_at, f.players[0]['pos']), 14)


def up_at(f, i, z, pos):
    """This trainer rides, at this place."""
    put(f, i, MEADOW, 50, 25)
    steed(f, i)
    up(f, i)
    f.players[i].update(region=z, pos=list(pos))
    f.players[i]['ride'].update(z=z, at=list(pos))


if __name__ == '__main__':
    unittest.main()
