"""Riding: water areas, handling, getting on and off, crossing seas, partners in the water, finds,
saves, and everything that can suddenly be gone.
"""
import gzip
import json
import math
import pickle
import sys
import tempfile
import unittest
from types import SimpleNamespace
from pathlib import Path
from random import Random
from unittest import mock

from activities import mount_rules, mounts
from activities.life import ITEMS
from activities.mount_rules import NEED, RIDES, SHORE, facing, ready
from battle.encounter import Encounter, member
from field.wild import Field
from rooms import saves
from rooms.session import Adventure
from stories.bay_data import GYARADOS
from stories.lake import LAPRAS, LEGEND
from world import places, seas
from world.regions import GATES, HEIGHT, MAPS, TILE, WIDTH, Z, cell, center, clear, sign_landing

WATER = [k for k, v in RIDES.items() if v['kind'] == 'water']
TOWN, BAY, LAKE, SAND, ROCK = map(Z, ('tide_town', 'shipwreck_bay', 'starfall_lake', 'white_sand',
                                      'rocky_shore'))

STEPS = .075, 1/30, .025  # seconds of one step: the server's (rooms/room.py) and finer ones
# Seconds for ten tapped routes in each sea, measured before mounts went round islets by themselves.
# The seas share one stream of random numbers. The lake has another shape since; it draws as if it still had its
# old number of nodes, so the routes of the seas after it stay the ones that were measured.
LAKE_NODES_THEN = 2266
# The bay: 31.1 s for 3858 px on its old map; the same draw on the new one gives 4572 px.
ROUTE_TIMES = {TOWN: 46.5, BAY: 36.8, LAKE: 79.9, SAND: 29.1, ROCK: 29.7}


def saved_room(folder):
    from test_saves import room
    return room(folder)


def write_save(path, data):
    path.write_bytes(gzip.compress(json.dumps(data, ensure_ascii=False).encode()))


def restored(path):
    from test_saves import restored as back
    return back(path)


def field(solo=False, form='lapras', bond=True, seat=0):
    game = Adventure()
    game.solo = solo
    game.open_picker()
    game.choose(0, [0])
    if game.field is None:
        game.choose(1, [1])
    f = game.field
    f.game = game
    for i in (0, 1):
        f.act(i, 'dismiss', None)
        f.panel[i] = None
    f.tide_story['active'] = False
    f.flags[GYARADOS] = '试过'
    if form:
        give(f, seat, form, bond)
    return f


def give(f, i, form, bond=True):
    from creatures.field_data import ROOT
    mon = dict(member(ROOT[form], 20, LAKE), form=form)
    if bond:
        mon['bond'] = {'lapras': LAPRAS, 'gyarados': GYARADOS}[form]
    f.add_mon(i, mon)
    f.gains[i] = None
    return len(f.books[i])-1


def put(f, i, z, x, y):
    f.stop(i)
    f.players[i].update(region=z, pos=center(x, y))
    f.players[i].pop('ride', None)


class Sea(unittest.TestCase):
    """Riding on the water, at the step of the real server. at_other_steps repeats it at shorter ones.
    After every step, whatever the test does, the mount is somewhere it floats."""
    step = STEPS[0]
    dt = .05  # outside of these tests; setUp puts step here

    def setUp(self):
        self.addCleanup(setattr, Sea, 'dt', Sea.dt)
        Sea.dt = self.step
        move = mounts.Mounts.tick_mount

        def checked(f, i, dt):
            move(f, i, dt)
            r = f.players[i].get('ride')
            if r and r['ph'] == 'ride' and RIDES[r['form']]['kind'] == 'water':
                self.assertTrue(seas.floats(r['z'], r['at']), (r['form'], r['z'], r['at']))
        patch = mock.patch.object(mounts.Mounts, 'tick_mount', checked)
        patch.start()
        self.addCleanup(patch.stop)


def at_other_steps(case):
    for n, step in enumerate(STEPS[1:]):
        name = '%s%s' % (case.__name__, ('Fine', 'Finest')[n])
        globals()[name] = type(name, (case,), dict(step=step, __module__=case.__module__))
    return case


def run(f, seconds, i=0, axis=None, dt=None, until=None):
    dt = dt or Sea.dt
    for _ in range(round(seconds/dt)):
        if axis:
            f.act(i, 'axis', list(axis))
        f.tick(dt)
        if until and until():
            return True
    return False


def ride(f, i=0):
    f.act(i, 'interact', {'ride': 'on'})
    run(f, 1.3)
    assert f.players[i].get('ride', {}).get('ph') == 'ride', f.notices[i]
    return f.players[i]['ride']


def afloat(f, z, x, y, i=0, a=0):
    """Put someone straight onto the water, riding."""
    p = f.players[i]
    f.stop(i)
    n, mon = f.mount_ready(i)
    p.update(region=z, pos=center(x, y))
    p['ride'] = f.seat(p, mon['form'], n, 0, center(x, y), a, mon)
    p['ride'].update(ph='ride', k=1)
    p['ride'].pop('from')
    p['face'] = facing(a)
    if not f.solo:
        f.offline[1-i] = True  # alone at sea; friends wait for each other (test_together_talk)
    if f.solo:
        q = f.players[1]
        q.update(region=z, pos=center(x, y))
        q['ride'] = f.seat(q, mon['form'], None, 1, center(x, y), a, mon)
        q['ride'].update(ph='ride', k=1)
    return p['ride']


class Water(unittest.TestCase):
    def test_neighbouring_seas_open_onto_each_other_and_the_lake_stays_apart(self):
        self.assertEqual([None, TOWN], [seas.beside(ROCK, -1), seas.beside(ROCK, 1)])
        self.assertEqual([ROCK, SAND], [seas.beside(TOWN, -1), seas.beside(TOWN, 1)])
        self.assertEqual([TOWN, BAY], [seas.beside(SAND, -1), seas.beside(SAND, 1)])
        self.assertEqual([SAND, None], [seas.beside(BAY, -1), seas.beside(BAY, 1)])
        self.assertEqual([None, None], [seas.beside(LAKE, -1), seas.beside(LAKE, 1)])
        # Both sides of an opening are water; a side without a neighbour never reaches the edge of
        # the map.
        for a, b in ((ROCK, TOWN), (TOWN, SAND), (SAND, BAY)):
            for y in seas.MOUTH:
                self.assertTrue(seas.open_water(a, [WIDTH*TILE-17, y*TILE+12]))
                self.assertTrue(seas.open_water(b, [17, y*TILE+12]))
        self.assertFalse(any(seas.node_pos(n)[0] < 2*TILE for n in seas.nodes(ROCK)))
        self.assertFalse(any(seas.node_pos(n)[0] > 62*TILE for n in seas.nodes(BAY)))
        # Neighbours by water are always neighbours by road as well.
        for rid in seas.COAST[:-1]:
            z = Z(rid)
            self.assertIn(seas.beside(z, 1), [g['to'] for g in GATES[z]])

    def test_every_sea_is_one_piece_and_the_main_lane_is_calm(self):
        for rid in seas.SEAS:
            z = Z(rid)
            for wild in (True, False):
                left = {n for n in seas.nodes(z) if wild or not seas.rough(z, seas.node_pos(n))}
                groups = []
                while left:
                    todo = [left.pop()]
                    size = 1
                    while todo:
                        i, j = todo.pop()
                        for n in ((i+1, j), (i-1, j), (i, j+1), (i, j-1)):
                            if n in left:
                                left.discard(n)
                                todo.append(n)
                                size += 1
                    groups.append(size)
                # Calm water only adds the corner inside a rapid (west corner of the rocky shore,
                # eye of the whirlpool).
                self.assertLessEqual(len(groups), 1 if wild else 2, (rid, wild, groups))
        for z in map(Z, seas.COAST):
            west = [17, 43*TILE] if seas.beside(z, -1) else [22*TILE, 43*TILE]
            east = [WIDTH*TILE-17, 43*TILE] if seas.beside(z, 1) else [55*TILE, 43*TILE]
            self.assertTrue(seas.sea_route(z, west, east))

    def test_a_pond_is_not_the_sea(self):
        """The lagoon in the palm wood of the white sand is not connected to the sea: no mount
        comes.
        """
        z = Z('white_sand')
        self.assertTrue(seas.floats(z, [17*TILE, 9*TILE]))
        self.assertFalse(seas.open_water(z, [17*TILE, 9*TILE]))

    def test_no_place_on_the_water_is_a_dead_end(self):
        """From every water cell that can be ridden one can swim to a shore to stand on that leads
        back to the road.
        """
        f = field()
        for rid in seas.SEAS:
            z = Z(rid)
            f.players[0]['region'] = z
            land = set()
            for n in seas.nodes(z):
                pos = seas.node_pos(n)
                spot = f.land_spot(0, pos)
                if spot and spot in SHORE[z]['main']:
                    land.add(n)
            self.assertGreater(len(land), 60, rid)
            near = lambda n: [m for m in ((n[0]+1, n[1]), (n[0]-1, n[1]), (n[0], n[1]+1),
                                          (n[0], n[1]-1)) if m in seas.nodes(z)]
            rough = lambda n: seas.rough(z, seas.node_pos(n))
            for wild in (False, True):
                go = lambda a, b: wild or not rough(b) or rough(a)
                out, todo = set(land), list(land)
                while todo:
                    a = todo.pop()
                    for b in near(a):
                        if b not in out and go(a, b):
                            out.add(b)
                            todo.append(b)
                back, todo = set(land), list(land)
                while todo:
                    b = todo.pop()
                    for a in near(b):
                        if a not in back and go(a, b):
                            back.add(a)
                            todo.append(a)
                self.assertEqual(set(), out-back, (rid, wild))
                if wild:
                    self.assertEqual(seas.nodes(z), out, rid)

    def test_islets_are_only_reachable_by_water_and_let_you_back_on(self):
        f = field()
        for rid, boxes in seas.ISLETS.items():
            z = Z(rid)
            for x, y, w, h in boxes:
                for i in range(w):
                    for j in range(h):
                        self.assertNotIn((x+i, y+j), SHORE[z]['main'])
                        self.assertIn((x+i, y+j), SHORE[z]['isle'])
                        self.assertTrue(clear(center(x+i, y+j), z))
                        self.assertIsNotNone(f.water_spot(z, center(x+i, y+j)), (rid, x+i, y+j))

    def test_finds_are_where_a_rider_or_a_walker_can_reach_them(self):
        self.assertEqual(len(seas.FINDS), len(seas.FIND))
        for q in seas.FINDS:
            z = Z(q['zone'])
            self.assertIn(q['item'], ITEMS)
            kind = MAPS[z]['rows'][q['y']][q['x']]
            self.assertTrue(seas.open_water(z, center(q['x'], q['y'])) if kind == '~'
                            else seas.islet(z, q['x'], q['y']), q['id'])

    def test_life_can_be_drawn_and_caught(self):
        from creatures.field_data import FORMS, LINES
        from transport.resources import FILES
        for rid, rows in seas.LIFE.items():
            self.assertTrue({'any', 'night'} <= {r[4] for r in rows})
            self.assertTrue({r[6] for r in rows} >= {'shy', 'drift'})
            for form, *_ in rows:
                self.assertIn(form, FORMS)
                for step in LINES[form] if form != 'dratini' else ():
                    self.assertTrue(any(f'/{p}{step}Walk.png' in FILES for p in ('wild_', '')),
                                    step)


@at_other_steps
class Riding(Sea):
    def test_get_on_swim_and_get_off(self):
        f = field()
        put(f, 0, TOWN, 5, 38)
        self.assertIn(['on', '', 'lapras'], f.mount_view(0)['mount']['do'])
        ride(f)
        r = f.players[0]['ride']
        self.assertEqual(r['at'], f.players[0]['pos'])
        speeds = []
        for _ in range(round(3/self.dt)):
            f.act(0, 'axis', [1, 0])
            f.tick(self.dt)
            speeds.append(f.players[0]['ride']['v'])
        # It takes a moment to start, and then stays at its speed.
        self.assertLess(speeds[round(.15/self.dt)-1], 30)
        self.assertGreater(max(speeds), RIDES['lapras']['speed']*.95)
        self.assertLessEqual(max(speeds), RIDES['lapras']['speed'])
        # After letting go it glides on for a while and stops.
        r = afloat(f, TOWN, 20, 43)
        r['v'] = 122
        f.axis[0] = None
        x = r['at'][0]
        run(f, .5)
        self.assertGreater(f.players[0]['ride']['at'][0]-x, 20)
        run(f, 5)
        self.assertEqual(0, f.players[0]['ride']['v'])
        self.assertFalse(f.players[0]['moving'])

    def test_turning_takes_time_and_the_dragon_swings_wide(self):
        width = {}
        for form in WATER:
            f = field(form=form)
            r = afloat(f, BAY, 20, 43, a=0)
            r['v'] = RIDES[form]['speed']
            faces = [f.players[0]['face']]
            top = r['at'][1]
            for _ in range(round(3/self.dt)):
                f.act(0, 'axis', [0, -1])
                f.tick(self.dt)
                if faces[-1] != f.players[0]['face']:
                    faces.append(f.players[0]['face'])
                if f.players[0]['face'] == 4:
                    break
            # Turning from east to north passes north-east instead of jumping.
            self.assertEqual([6, 5, 4], faces[-3:], form)
            width[form] = r['at'][0]-20*TILE
            self.assertLess(r['at'][1], top)
        self.assertGreater(width['gyarados'], width['lapras']*1.5)

    def test_getting_off_at_every_shore(self):
        """Really get off at every landing of the five waters: the cell is free and leads away,
        the mount waits beside it, and pressing again gets back on.
        """
        f = field()
        from world.regions import route
        for rid in seas.SEAS:
            z = Z(rid)
            f.players[0]['region'] = z
            nodes = sorted(n for n in seas.nodes(z) if f.land_spot(0, seas.node_pos(n)))
            for n in nodes[::17]:
                pos = seas.node_pos(n)
                afloat(f, z, 0, 0)
                f.players[0]['pos'] = list(pos)
                f.players[0]['ride']['at'] = list(pos)
                f.grace[0] = f.now+99  # keep wild partners on land from attacking for now
                f.act(0, 'interact', {'ride': 'off'})
                for _ in range(round(1/self.dt)):
                    f.tick(self.dt)
                    f.bay_scene = None
                p = f.players[0]
                self.assertNotIn('ride', p, (rid, pos, f.notices[0]))
                self.assertTrue(clear(p['pos'], z, f.walls(0, z)), (rid, pos))
                spot = cell(p['pos'])
                self.assertTrue(spot in SHORE[z]['isle']
                                or route(p['pos'], center(*sign_landing(z)), z, travel=True,
                                         blocked=f.walls(0, z)), (rid, spot))
                f.panel[0] = None
                self.assertIsNotNone(f.mount_offer(0), (rid, pos))

    def test_the_dragon_enters_rough_water_and_lapras_refuses(self):
        for form, wild in (('lapras', False), ('gyarados', True)):
            f = field(form=form)
            r = afloat(f, ROCK, 15, 43, a=math.pi)
            run(f, 6, axis=(-1, 0))
            self.assertEqual(wild, r['at'][0] < 10*TILE, form)
        self.assertIn('急流', self.say_rough())

    def say_rough(self):
        f = field()
        afloat(f, SAND, 34, 42, a=math.pi/2)
        run(f, 1.5, axis=(0, 1))
        return (f.notices[0] or ['', ''])[1]

    def test_already_inside_rough_water_you_can_always_leave(self):
        f = field()
        r = afloat(f, BAY, 7, 32)
        run(f, 8, axis=(1, 0))
        self.assertFalse(seas.rough(BAY, r['at']))

    def test_a_place_in_the_journal_answers_a_rider(self):
        """Pressed on the water, the entries of "nearby" did nothing and said nothing."""
        f = field()
        put(f, 0, TOWN, 5, 38)
        r = ride(f)
        for action, value in (('site', 'lake_first'), ('interact', {'talk': 'x'}), ('sign', r['z'])):
            f.notices[0] = None
            f.act(0, action, value)
            self.assertIn('先靠岸', str(f.notices[0]), action)
            self.assertTrue(f.players[0].get('ride'))

    def test_only_rides_when_the_partner_is_willing(self):
        f = field(bond=False)
        n = f.party[0][-1]
        put(f, 0, TOWN, 5, 38)
        self.assertEqual([], f.mount_view(0)['mount']['do'])
        f.act(0, 'interact', {'ride': 'on'})
        run(f, .2)
        self.assertNotIn('ride', f.players[0])
        put(f, 0, TOWN, 12, 24)
        for k in range(12):
            for axis in ((1, 0), (-1, 0)):
                run(f, 4.5, axis=axis)
        self.assertTrue(ready(f.books[0][n]), f.books[0][n].get('walked'))
        self.assertGreaterEqual(f.books[0][n]['walked'], NEED)
        put(f, 0, TOWN, 5, 38)
        ride(f)

    def test_tap_on_the_water_swims_there(self):
        f = field()
        r = afloat(f, LAKE, 20, 16)
        goal = [int(v) for v in center(46, 13)]
        f.act(0, 'move', goal)
        run(f, 25, until=lambda: math.dist(r['at'], goal) < 14)
        self.assertLess(math.dist(r['at'], goal), 14)

    def test_no_mount_is_offered_to_whoever_watches_a_little_scene(self):
        """The press was refused, but the key went on saying "ride" through the whole scene."""
        f = field()
        put(f, 0, TOWN, 5, 38)
        self.assertIn(['on', '', 'lapras'], f.mount_view(0)['mount']['do'])
        f.egg_scene = dict(egg=SimpleNamespace(z=TOWN, hush=''), home=None, seat=1,
                           cast={'one': {'pos': list(f.players[0]['pos'])}})
        self.assertEqual([], [d for d in f.mount_view(0)['mount']['do'] if d[0] in ('on', 'join')])
        f.act(0, 'interact', {'ride': 'on'})
        self.assertFalse(f.players[0].get('ride'))
        f.egg_scene = None
        self.assertIn(['on', '', 'lapras'], f.mount_view(0)['mount']['do'])


@at_other_steps
class Crossing(Sea):
    def test_swim_from_the_town_to_the_wreck_bay(self):
        f = field()
        r = afloat(f, TOWN, 34, 43)
        self.assertTrue(run(f, 60, axis=(1, 0), until=lambda: f.players[0]['region'] == BAY))
        self.assertTrue({TOWN, SAND, BAY} <= set(f.visited[0]) | {TOWN})
        self.assertGreater(r['v'], 60)
        self.assertTrue(run(f, 60, axis=(-1, 0), until=lambda: f.players[0]['region'] == ROCK))

    def test_a_friend_ashore_is_waited_for_unless_nobody_is_there(self):
        f = field()
        afloat(f, TOWN, 58, 43)
        put(f, 1, TOWN, 34, 36)
        f.offline[:] = [False, False]
        f.pressed_at[1] = f.now
        run(f, 6, axis=(1, 0))
        self.assertEqual([TOWN, TOWN], [p['region'] for p in f.players])
        # One press, and the friend sits behind on the other side.
        g = pickle.loads(pickle.dumps(f))
        told = g.trip_view(1)['departing']
        self.assertIn('出发', told['text'])
        g.act(1, 'along', [told['ticket'], True])
        self.assertEqual([SAND, SAND], [p['region'] for p in g.players])
        self.assertEqual([0, 1], [p['ride']['seat'] for p in g.players])
        self.assertEqual(g.players[0]['pos'], g.players[1]['pos'])
        self.assertIsNone(g.trip_view(1)['departing'])
        self.assertTrue(run(g, 3, axis=(-1, 0), until=lambda: g.players[0]['region'] == TOWN))
        self.assertEqual(TOWN, g.players[1]['region'])
        # Off the mount meanwhile: nobody can set out from there.
        g = pickle.loads(pickle.dumps(f))
        g.players[0].pop('ride')
        g.act(1, 'along', [told['ticket'], True])
        self.assertEqual([TOWN, TOWN], [p['region'] for p in g.players])
        f.pressed_at[1] = f.now-61
        self.assertTrue(run(f, 6, axis=(1, 0), until=lambda: f.players[0]['region'] == SAND))
        self.assertEqual(SAND, f.players[1]['region'])
        self.assertEqual(1, f.players[1]['ride']['seat'])

    def test_who_comes_back_while_the_friend_is_at_sea_sits_behind_them(self):
        f = field()
        afloat(f, SAND, 30, 43)
        put(f, 1, TOWN, 34, 36)
        f.set_presence([False, True])
        f.set_presence([False, False])
        run(f, .1)
        self.assertEqual([SAND, SAND], [p['region'] for p in f.players])
        self.assertEqual([0, 1], [p['ride']['seat'] for p in f.players])

    def test_a_closed_story_stays_closed(self):
        f = field()
        f.tide_story['active'] = True
        f.visited = [[TOWN], [TOWN]]
        f.players[1]['region'] = TOWN
        self.assertFalse(f.gate_open(TOWN, SAND))
        afloat(f, TOWN, 58, 43)
        run(f, 6, axis=(1, 0))
        self.assertEqual(TOWN, f.players[0]['region'])
        self.assertIn('还去不了', f.notices[0][1])
        f = field()
        f.flags.pop(GYARADOS)
        afloat(f, SAND, 58, 43)
        run(f, 6, axis=(1, 0))
        self.assertEqual(SAND, f.players[0]['region'])
        self.assertIn('沉船湾', f.notices[0][1])
        put(f, 0, BAY, 23, 38)
        f.panel[0] = None
        f.act(0, 'interact', {'ride': 'on'})
        self.assertNotIn('ride', f.players[0])

    def test_the_island_waits_for_the_rain_story(self):
        f = field()
        afloat(f, LAKE, 26, 14)  # west of the island
        self.assertIsNone(f.land_spot(0, f.players[0]['ride']['at']))
        f.seen[0][LEGEND] = '胜利'
        self.assertIsNotNone(f.land_spot(0, f.players[0]['ride']['at']))

    def test_the_title_card_shows_when_arriving_by_water(self):
        f = field()
        f.title_seen = [set(), set()]
        afloat(f, TOWN, 60, 43)
        run(f, 4, axis=(1, 0), until=lambda: f.players[0]['region'] == SAND)
        run(f, .3)
        self.assertEqual('white_sand', f.title_at[0] == SAND and 'white_sand')
        f = field()
        f.title_seen = [set(), set()]
        afloat(f, SAND, 60, 43)
        run(f, 4, axis=(1, 0), until=lambda: f.players[0]['region'] == BAY)
        run(f, .3)
        self.assertEqual('shipwreck_bay' in f.title_order, True)
        self.assertIsNotNone(f.title_view(0))


@at_other_steps
class Together(Sea):
    def pair(self):
        f = field()
        put(f, 0, TOWN, 5, 38)
        put(f, 1, TOWN, 4, 38)
        ride(f)
        self.assertIn(['join', '', 'lapras'], f.mount_view(1)['mount']['do'])
        f.act(1, 'interact', {'ride': 'join'})
        run(f, 1.3)
        self.assertEqual(1, f.players[1]['ride']['seat'])
        return f

    def test_both_reach_the_island_side_by_side(self):
        """The first crossing lands on the island even with the bank nearer, on two cells."""
        f = self.pair()
        f.flags[LAPRAS] = '1'
        for x in range(24, 40):
            for y in range(9, 18):
                if any(f.on_island(center(*spot)) for spot in [f.land_spot(0, center(x, y))] if spot):
                    break
            else:
                continue
            break
        else:
            self.fail('no water beside the island')
        for i in (0, 1):
            f.players[i].update(region=LAKE, pos=center(x, y))
            f.players[i]['ride']['at'] = center(x, y)
        f.mount_off(0)
        landed = [tuple(f.players[i]['ride']['to']) for i in (0, 1)]
        self.assertNotEqual(*landed)
        self.assertTrue(all(f.on_island(at) for at in landed), landed)

    def test_a_friend_sits_behind_and_rides_across(self):
        f = self.pair()
        self.assertTrue(run(f, 30, axis=(1, 0), until=lambda: f.players[0]['region'] == SAND))
        self.assertEqual(SAND, f.players[1]['region'])
        self.assertEqual(f.players[0]['pos'], f.players[1]['pos'])
        # The stick of the back seat does not pull the mount away, but waving works.
        run(f, 5)
        x = f.players[0]['pos'][0]
        run(f, 1, i=1, axis=(-1, 0))
        self.assertEqual(x, f.players[0]['pos'][0])
        f.act(1, 'interact', {'ride': 'wave'})
        self.assertEqual('wave', f.players[1]['ride']['act'][1])

    def test_both_get_off_together_and_the_back_rider_can_leave_alone(self):
        f = self.pair()
        f.act(1, 'interact', {'ride': 'off'})
        run(f, 1)
        self.assertNotIn('ride', f.players[1])
        self.assertIn('ride', f.players[0])
        f.act(1, 'interact', {'ride': 'join'})
        run(f, 1.3)
        f.act(0, 'interact', {'ride': 'off'})
        run(f, 1)
        for p in f.players:
            self.assertNotIn('ride', p)
            self.assertTrue(clear(p['pos'], TOWN))
        self.assertNotEqual(f.players[0]['pos'], f.players[1]['pos'])
        self.assertEqual('lapras', f.players[0]['moor']['form'])

    def test_when_the_front_rider_drops_out_the_friend_can_steer_home(self):
        f = self.pair()
        f.offline[0] = True
        x = f.players[1]['pos'][0]
        run(f, 3, i=1, axis=(1, 0))
        self.assertGreater(f.players[1]['pos'][0]-x, 60)

    def test_the_dragon_carries_both_trainers(self):
        f = field(form='gyarados')
        put(f, 0, TOWN, 5, 38)
        put(f, 1, TOWN, 4, 38)
        ride(f)
        self.assertIn(['join', '', 'gyarados'], f.mount_view(1)['mount']['do'])
        f.act(1, 'interact', {'ride': 'join'})
        run(f, 1.3)
        run(f, 1, axis=(1, 0))
        self.assertEqual(f.players[0]['pos'], f.players[1]['pos'])

    def swap(self, f, i):
        f.act(i, 'interact', {'ride': 'swap'})

    def test_riders_change_seats_while_it_stands_still(self):
        f = self.pair()
        run(f, 1, axis=(1, 0))
        self.swap(f, 1)
        self.assertEqual([0, 1], [p['ride']['seat'] for p in f.players])  # still moving
        run(f, 4)
        self.assertIn(['swap', '', 'lapras'], f.mount_view(1)['mount']['do'])
        self.assertNotIn(['swap', '', 'lapras'], f.mount_view(0)['mount']['do'])
        self.swap(f, 0)  # only the rear rider can ask for it
        self.assertEqual([0, 1], [p['ride']['seat'] for p in f.players])
        # Pressed twice, and by both in the same tick: they change once.
        for i in (1, 1, 0):
            self.swap(f, i)
        self.assertEqual([1, 0], [p['ride']['seat'] for p in f.players])
        x = f.players[0]['pos'][0]
        run(f, 1.5, axis=(1, 0))
        self.assertAlmostEqual(x, f.players[0]['pos'][0], delta=4)
        run(f, 2, i=1, axis=(1, 0))
        self.assertGreater(f.players[0]['pos'][0], x+40)
        self.assertEqual(f.players[0]['pos'], f.players[1]['pos'])

    def test_the_mount_stays_its_owners_after_a_change_of_seats(self):
        f = self.pair()
        self.swap(f, 1)
        r = f.players[1]['ride']
        self.assertEqual((0, 0), (r['seat'], r['of']))
        run(f, 1)
        self.assertIs(r, f.players[1]['ride'])  # it is not in the driver's team
        f.act(1, 'interact', {'ride': 'off'})
        run(f, 1)
        self.assertEqual([None, None], [p.get('ride') for p in f.players])
        self.assertEqual('lapras', f.players[0]['moor']['form'])
        self.assertNotIn('moor', f.players[1])
        # When the owner releases it, both are put ashore.
        f = self.pair()
        self.swap(f, 1)
        f.books[0][f.players[1]['ride']['n']]['released'] = 1
        run(f, .2)
        self.assertEqual([None, None], [p.get('ride') for p in f.players])

    def test_no_change_of_seats_while_the_front_rider_is_busy_or_gone(self):
        f = self.pair()
        f.offline[0] = True
        self.swap(f, 1)
        self.assertEqual(1, f.players[1]['ride']['seat'])
        f.offline[0] = False
        f.panel[0] = ('meadow', 1)
        self.swap(f, 1)
        self.assertEqual(1, f.players[1]['ride']['seat'])

    def test_changed_seats_survive_a_reload(self):
        with tempfile.TemporaryDirectory() as folder:
            r = saved_room(Path(folder))
            f = r.game.field
            f.tide_story['active'] = False
            f.panel[:] = [None, None]
            give(f, 0, 'lapras')
            put(f, 0, TOWN, 5, 38)
            put(f, 1, TOWN, 4, 38)
            ride(f)
            f.act(1, 'interact', {'ride': 'join'})
            run(f, 1.3)
            self.swap(f, 1)
            self.assertEqual(0, f.players[1]['ride']['seat'])
            r.save()
            back = restored(r.path).game.field
            self.assertEqual([1, 0], [p['ride']['seat'] for p in back.players])
            self.assertEqual(0, back.players[1]['ride']['of'])

    def test_a_solo_companion_always_comes_along(self):
        for form in WATER:
            f = field(solo=True, form=form)
            put(f, 0, TOWN, 5, 38)
            put(f, 1, TOWN, 5, 37)
            ride(f)
            self.assertEqual(1, f.players[1]['ride']['seat'])
            self.assertTrue(run(f, 30, axis=(1, 0), until=lambda: f.players[0]['region'] == SAND))
            self.assertEqual(SAND, f.players[1]['region'])


@at_other_steps
class NeverStuck(Sea):
    def dry(self, f, i=0):
        p = f.players[i]
        self.assertNotIn('ride', p)
        self.assertTrue(clear(p['pos'], p['region'], f.walls(i, p['region'])), p['pos'])
        self.assertIn(cell(p['pos']), SHORE[p['region']]['main'])

    def test_boxing_or_releasing_the_mount_on_the_water(self):
        f = field()
        afloat(f, SAND, 20, 43)
        n = f.players[0]['ride']['n']
        f.act(0, 'team', ['box', n])
        run(f, .2)
        self.assertIn('ride', f.players[0], 'a story partner comes from the box too')
        f.books[0][n].pop('bond')
        run(f, .2)
        self.assertNotIn(n, f.party[0])
        self.dry(f)
        self.assertIn('岸', f.notices[0][1])

    def test_an_islet_without_a_mount_sends_you_back(self):
        f = field()
        put(f, 0, SAND, 25, 42)
        run(f, .3)
        self.assertEqual((25, 42), cell(f.players[0]['pos']))
        f.books[0][f.party[0][-1]].pop('bond')
        f.act(0, 'team', ['box', f.party[0][-1]])
        run(f, .3)
        self.dry(f)

    def audit(self):
        sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'tools'))
        self.addCleanup(sys.path.pop, 0)
        import walk_audit
        return walk_audit

    def test_a_stick_goes_round_an_islet_steady_or_shaky(self):
        # The stick has 16 directions. Sliding up and slipping down took turns in front of an islet,
        # and with a shaky hand (one direction to either side) the side to go round was forgotten.
        walk_audit = self.audit()
        self.enterContext(mock.patch.object(walk_audit, 'DT', self.dt))
        f, plain = walk_audit.sea_field(), math.atan2
        for z, a, b in ((TOWN, (32, 69), (122, 80)), (SAND, (78, 84), (31, 87))):
            for seed in (None, *range(8)):
                form, rng = ('lapras', 'gyarados')[(seed or 0) % 2], Random(seed)
                act = f.tick_mount

                def shaky(i, dt):
                    x, y, until = f.axis[0]
                    turn = rng.choice((-1, 0, 0, 1))*math.pi/8 if seed is not None else 0
                    f.axis[0] = (math.cos(plain(y, x)+turn), math.sin(plain(y, x)+turn), until)
                    act(i, dt)
                with mock.patch.object(f, 'tick_mount', shaky), self.subTest(z=z, seed=seed):
                    self.assertIsNone(walk_audit.steer(f, z, form, seas.node_pos(a), seas.node_pos(b)))

    def ride(self, f, at, degrees, seconds, form='lapras', z=TOWN):
        """Hold the stick steady from a point on the water. Returns the ride."""
        r = afloat(f, z, *cell(at))
        n = next(n for n in f.party[0] if f.books[0][n]['form'] == form)
        r.update(form=form, n=n, at=list(at), a=math.radians(degrees))
        f.players[0]['pos'] = list(at)
        f.sea_goal[0] = []
        f.grace[0] = f.now+99  # nobody on the shore attacks for now
        a = math.radians(degrees)
        run(f, seconds, axis=(math.cos(a), math.sin(a)))
        return r

    def test_only_a_turned_stick_changes_the_side_at_an_islet(self):
        f = self.audit().sea_field()
        x0, y0, w, h = seas.ISLETS['tide_town'][0]
        middle = [(x0-1)*TILE, (y0+h/2)*TILE]
        r = self.ride(f, middle, 0, .8)
        side = r['round'][1]
        y = r['at'][1]
        run(f, .1, axis=(.93, -.37*side))  # a shaky hand: on it goes
        self.assertEqual(side, r['round'][1])
        self.assertGreater((r['at'][1]-y)*side, 0)
        run(f, .8, axis=(.6, -.8*side))    # turned to the other side
        self.assertNotEqual(side, (r.get('round') or (0, 0))[1])
        run(f, .1)                         # let go: forgotten
        self.assertNotIn('round', r)

    def test_leaning_into_the_shore_does_not_slow_the_ride(self):
        # Pixels along a straight shore in 2 s, before mounts learned to go round islets.
        f = self.audit().sea_field()
        start = next(p for p in map(seas.node_pos, sorted(seas.nodes(TOWN)))
                     if all(seas.floats(TOWN, (p[0]+k, p[1])) and not seas.floats(TOWN, (p[0]+k, p[1]+20))
                            for k in range(0, 281, 20)))
        before = {.075: (267, 261, 224, 204), 1/30: (265, 251, 176, 156), .025: (263, 242, 156, 135)}
        for degrees, least in zip((4, 8, 15, 25), before[self.dt]):
            with self.subTest(degrees):
                r = self.ride(f, start, degrees, 2, 'gyarados')
                self.assertGreater(r['at'][0]-start[0], least*.95)

    def test_a_steady_lean_is_never_carried_to_the_other_side(self):
        f = self.audit().sea_field()
        for x in range(780, 1160, 40):     # north against the quay, a little to the left
            if seas.floats(TOWN, (x, 1010)):
                with self.subTest(x):
                    self.assertLess(self.ride(f, (x, 1010), -104, 6)['at'][0], x+TILE/2)
        self.assertLess(self.ride(f, (1266, 1026), 102, 6, 'gyarados')['at'][0], 1266)
        rng = Random(3)
        for z in (TOWN, SAND, BAY, LAKE):
            near = [p for p in map(seas.node_pos, sorted(seas.nodes(z)))
                    if any(not seas.floats(z, (p[0]+a, p[1]+b)) for a, b in ((26, 0), (-26, 0), (0, 26), (0, -26)))]
            for p in rng.sample(near, 40):
                ahead, lean = rng.randrange(4)*90, rng.uniform(3, 40)*rng.choice((1, -1))
                with mock.patch.object(seas, 'current', lambda z, pos: None), self.subTest(z=z, p=p, ahead=ahead, lean=lean):
                    r = self.ride(f, p, ahead+lean, 3, 'gyarados', z)
                    if r['z'] == z:
                        q = math.radians(ahead)
                        off = (r['at'][1]-p[1])*math.cos(q)-(r['at'][0]-p[0])*math.sin(q)
                        self.assertGreater(off*(1 if lean > 0 else -1), -TILE/2-1)

    def test_tapped_goals_are_reached_no_later(self):
        # Seconds over the same routes before mounts learned to go round islets, and now.
        f, rng, spent = self.audit().sea_field(), Random(31), {}
        for z in ROUTE_TIMES:
            nodes = sorted(seas.nodes(z))
            spent[z] = 0
            for _ in range(10):
                drawn = rng.sample(range(LAKE_NODES_THEN if z == LAKE else len(nodes)), 2)
                a, b = (seas.node_pos(nodes[q % len(nodes)]) for q in drawn)
                way = seas.sea_route(z, a, b, True)
                if not way:
                    continue
                r = self.ride(f, a, 0, 0, 'gyarados', z)
                f.sea_goal[0] = [list(q) for q in way]
                t = 0
                while f.sea_goal[0] and r['z'] == z and t < 40:
                    f.now += self.dt
                    f.tick_mount(0, self.dt)
                    t += self.dt
                spent[z] += t
        for z, before in ROUTE_TIMES.items():
            self.assertLess(spent[z], before+1, z)

    def test_a_long_step_at_a_corner_ends_on_the_water(self):
        # One step of Gyarados is up to 15.6 px: it was put on the bank, where nothing moved any more.
        f = self.audit().sea_field()
        for z, at, degrees in ((BAY, (846, 1110), 0), (ROCK, (246, 786), 0), (BAY, (246, 690), 0),
                               (BAY, (210, 438), 90), (ROCK, (846, 1110), 180), (SAND, (930, 1026), 270),
                               (LAKE, (942, 498), 0), (LAKE, (1110, 726), 180)):
            with self.subTest(z=z, at=at):
                r = self.ride(f, at, degrees, 8, 'gyarados', z)
                if r['z'] == z:  # and it can still go away from there
                    here, a = list(r['at']), math.radians(degrees+180)
                    run(f, 4, axis=(math.cos(a), math.sin(a)))
                    self.assertTrue(r['z'] != z or math.dist(here, r['at']) > 40, here)

    def test_any_way_anywhere_floats_after_every_step(self):
        f, rng = self.audit().sea_field(), Random(9)  # Sea.setUp looks at every step
        for z in (TOWN, SAND, BAY, ROCK, LAKE):
            spots = [p for p in map(seas.node_pos, sorted(seas.nodes(z)))
                     if any(not seas.floats(z, (p[0]+a, p[1]+b)) for a, b in ((26, 0), (-26, 0), (0, 26), (0, -26)))]
            for n, p in enumerate(rng.sample(spots, 60)):
                form = WATER[n % 2]
                if RIDES[form]['wild'] or not seas.rough(z, p):
                    with self.subTest(z=z, p=p, form=form):
                        self.ride(f, p, rng.randrange(16)*22.5, 4, form, z)

    def test_a_mount_on_the_bank_comes_back_to_the_water(self):
        for form in WATER:
            f = field(form=form)
            for z, at in ((BAY, (1457.5, 1125.6)), (ROCK, (545.5, 801.6)), (LAKE, (1320.5, 512.3)), (TOWN, (30, 30))):
                with self.subTest(form=form, z=z):
                    self.assertFalse(seas.floats(z, at))
                    r = afloat(f, z, *cell(at))
                    r['at'] = list(at)
                    run(f, .1)  # nobody pushes
                    self.assertTrue(seas.open_water(z, r['at']))
                    self.assertFalse(form == 'lapras' and seas.rough(z, r['at']))
                    if at != (30, 30):
                        self.assertLess(math.dist(at, r['at']), 2*TILE)

    def test_teleports_and_scenes_put_the_mount_away(self):
        f = field()
        afloat(f, SAND, 20, 43)
        f.players[0].update(region=TOWN, pos=center(*sign_landing(TOWN)))
        run(f, .2)
        self.dry(f)
        afloat(f, BAY, 20, 43)
        with mock.patch.object(f, 'bay_held', lambda i: i == 0):
            f.tick_mounts(self.dt)
        self.dry(f)

    def test_battle_keeps_the_seat(self):
        f = field()
        r = afloat(f, LAKE, 20, 16)
        run(f, .2)
        m = f.spawn(LAKE, center(22, 16), 'goldeen')
        m.update(key='goldeen', level=2, rank=1, water=True, manner='drift', hour='any', wind=0,
                 next=f.now+99)
        r['v'] = 100
        self.assertIsNotNone(f.capture(0, m))
        with mock.patch('battle.encounter.Match'):
            f.act(0, 'challenge', m['id'])
            self.assertIsInstance(f.fights[0], Encounter)
            at = list(r['at'])
            run(f, 2, axis=(1, 0))
            self.assertLess(math.dist(at, r['at']), 40)
            f.fights[0].game.joined = False
            f.finish(0, 'victory')
        f.act(0, 'ok', None)
        run(f, .2)
        self.assertEqual('ride', f.players[0]['ride']['ph'])
        self.assertIn(m['id'], f.wild)
        self.assertGreater(m['down'], f.now)
        self.assertTrue(f.capture(0, m).down)

    def test_walking_actions_are_ignored_on_the_water(self):
        f = field()
        afloat(f, LAKE, 33, 28)
        for action, value in (('sneak', None), ('site', 'lake_shore'), ('interact', 0),
                              ('interact', [20, 16]), ('sign', 0)):
            f.act(0, action, value)
        self.assertIsNone(f.walk_to[0])
        self.assertFalse(f.players[0]['sneak'])

    def test_garbage_from_a_client_is_harmless(self):
        f = field()
        for value in ({'ride': None}, {'ride': 5}, {'ride': 'off'}, {'ride': 'find', 'id': 7},
                      {'ride': 'find', 'id': []}, {'ride': 'fish'}, {'ride': 'join'},
                      {'ride': 'pet'}, {'ride': {}}):
            f.act(0, 'interact', value)
        afloat(f, LAKE, 20, 16)
        for value in ({'ride': []}, {'ride': 'on'}, {'ride': 'find', 'id': {}}, {'ride': 'join'}):
            f.act(0, 'interact', value)
        for value in ([float('nan'), 1], None, [1], ['a', 'b'], [10**9, -5]):
            f.act(0, 'move', value)
        f.act(0, 'approach', 'x')
        run(f, .3)
        self.assertEqual('ride', f.players[0]['ride']['ph'])


class Encounters(unittest.TestCase):
    def test_life_gathers_around_riders_and_leaves_with_them(self):
        f = field()
        afloat(f, LAKE, 20, 16)
        run(f, 25)
        swim = [m for m in f.local[LAKE].values() if m.get('water')]
        self.assertGreaterEqual(len(swim), 5)
        self.assertLessEqual(len(swim), mount_rules.LIFE_COUNT)
        for m in swim:
            self.assertTrue(seas.floats(LAKE, m['pos']))
        # Nobody on land reaches one in the water; only a rider can fight it or throw a ball.
        put(f, 1, LAKE, 12, 28)
        for m in swim:
            self.assertIsNone(f.capture(1, dict(m, pos=list(f.players[1]['pos']))))
        put(f, 0, LAKE, 30, 38)
        run(f, 25)
        self.assertEqual([], [m for m in f.local[LAKE].values() if m.get('water')])

    def one(self, f, manner, form, dx):
        x, y = f.players[0]['ride']['at']
        z = f.players[0]['region']
        m = f.spawn(z, [x+dx, y], form)
        m.update(key=form, water=True, manner=manner, hour='any', wind=6, next=0, home=[x+dx, y])
        return m

    def test_shy_curious_and_playful(self):
        for manner, form in (('shy', 'horsea'), ('follow', 'goldeen'), ('bump', 'magikarp')):
            f = field()
            r = afloat(f, LAKE, 20, 17)
            f.sea_next[LAKE] = 1e9
            m = self.one(f, manner, form, 100)
            d = []
            for _ in range(120):
                f.tick(.05)
                d.append(math.dist(m['pos'], r['at']))
            if manner == 'shy':
                self.assertGreater(max(d), 160)
            elif manner == 'follow':
                self.assertLess(min(d), 85)
            else:
                self.assertGreater(r['hit'], 0)

    def test_night_life_is_different(self):
        f = field()
        for night, form in ((True, 'chinchou'), (False, 'chinchou')):
            with mock.patch.object(f.life, 'night', lambda now, night=night: night):
                r = [f.players[0]]
                r[0].update(region=BAY, pos=center(20, 42))
                keys = {m['key'] for m in (f.sea_spawn(BAY, r) for _ in range(60)) if m}
            self.assertEqual(night, form in keys)
            for m in list(f.local[BAY].values()):
                if m.get('water'):
                    f.take(m)

    def test_who_only_swims_stays_on_open_water(self):
        """They appear, stroll and go home in the water of every sea, and never under a pier or a bridge."""
        for rid in seas.SEAS:
            z, f = Z(rid), field()
            f.flags.update(lake_lapras='x')
            rows, seen = MAPS[z]['rows'], 0
            free = sorted(n for n in seas.nodes(z) if mount_rules.roomy(z, seas.node_pos(n)))
            for n in free[::max(1, len(free)//6)]:
                f.players[0].update(region=z, pos=seas.node_pos(n))
                afloat(f, z, *(int(q//24) for q in seas.node_pos(n)))
                f.sea_next[z] = 0
                for _ in range(300):
                    f.tick(.1)
                    for m in f.local[z].values():
                        if m.get('water'):
                            seen += 1
                            for at in (m['pos'], m['home']):
                                self.assertEqual('~', rows[int(at[1]//24)][int(at[0]//24)], (rid, m['key'], at))
            self.assertGreater(seen, 2000, rid)

    def test_no_wild_lapras_at_the_lake_before_the_one_in_the_net_has_joined(self):
        f = field()
        rider = [f.players[0]]
        rider[0].update(region=LAKE, pos=center(20, 16))

        def met():
            keys = set()
            for _ in range(700):
                m = f.sea_spawn(LAKE, rider)
                if m:
                    keys.add(m['key'])
                    f.take(m)
            return keys
        self.assertNotIn('lapras', met())
        f.flags['lake_lapras'] = 'x'  # freed, but not yet with them
        with mock.patch.object(f, 'shared_story_claimed', lambda key: False):
            self.assertNotIn('lapras', met())
        with mock.patch.object(f, 'shared_story_claimed', lambda key: key == 'lake_lapras'):
            self.assertIn('lapras', met())

    def test_finds_are_once_for_both_and_kept(self):
        f = field()
        afloat(f, TOWN, 30, 43)
        run(f, .1)
        self.assertEqual(['find', 'tide_bottle', 'bottle'], f.mount_view(0)['mount']['do'][0])
        before = f.life.bags[0].get('bait', 0)
        f.act(0, 'interact', {'ride': 'find', 'id': 'tide_bottle'})
        f.act(0, 'interact', {'ride': 'find', 'id': 'tide_bottle'})
        self.assertEqual(min(ITEMS['bait'][1], before+3), f.life.bags[0]['bait'])
        self.assertIsNotNone(f.keepsake(0, 'sea_tide_bottle'))
        self.assertNotIn('tide_bottle', f.mount_view(0)['mount']['finds'])
        # Gone from the water for the friend too, who received the same.
        self.assertIn('sea:tide_bottle', f.seen[1])
        self.assertEqual(min(ITEMS['bait'][1], before+3), f.life.bags[1]['bait'])
        self.assertIsNotNone(f.keepsake(1, 'sea_tide_bottle'))

    def test_fishing_from_its_back(self):
        f = field()
        afloat(f, LAKE, 20, 16)
        f.act(0, 'interact', {'ride': 'fish'})
        line = f.life.lines[0]
        self.assertEqual('~', MAPS[LAKE]['rows'][line['y']][line['x']])
        m = f.hook(0, 'poliwag', 5, 0)
        self.assertTrue(seas.floats(LAKE, m['pos']))
        self.assertIsNotNone(f.capture(0, m))


class Town(unittest.TestCase):
    """Maple Bridge: the little train, the activities and riding do not get in each other's way,
    and the river in town cannot be ridden.
    """

    def test_the_town_river_is_not_rideable(self):
        z = Z('maple_bridge')
        self.assertNotIn(z, SHORE)
        f = field()
        rows = MAPS[z]['rows']
        banks = [(x, y) for y in range(1, HEIGHT-1) for x in range(1, WIDTH-1)
                 if rows[y][x] in '.=+,'
                 and any(rows[y+b][x+a] == '~' for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1)))]
        self.assertGreater(len(banks), 40)
        for x, y in banks[::7]:
            put(f, 0, z, x, y)
            self.assertIsNone(f.mount_offer(0))
            f.act(0, 'interact', {'ride': 'on'})
            self.assertNotIn('ride', f.players[0])

    def test_a_rider_cannot_board_the_train_or_start_a_game(self):
        from stories.maple_town import PLACES
        self.assertFalse(set(PLACES) & set(SHORE))
        f = field()
        r = afloat(f, SAND, 20, 43)
        for site in [k for k in places.SPOTS if 'train' in k or 'town' in k or 'maple' in k]:
            f.act(0, 'site', site)
            f.act(0, 'interact', {'site': site})
        for key in ('a', 'b', 'x', ['hit', 'left']):
            f.act(0, 'town', key)
        self.assertEqual(([None, None], [None, None]), (list(f.town_ride), list(f.town_play)))
        self.assertIs(r, f.players[0]['ride'])
        # If some road ever brings a rider into town, the mount is put away instead of walking the
        # streets.
        f.players[0]['region'] = Z('maple_bridge')
        run(f, .3)
        self.assertNotIn('ride', f.players[0])

    def test_nobody_mounts_from_the_train(self):
        f = field()
        put(f, 0, SAND, 36, 39)
        self.assertIsNotNone(f.mount_offer(0))
        f.town_ride[0] = dict(car=1, since=f.now)
        self.assertIsNone(f.mount_offer(0))

    def test_no_other_story_replaces_a_riding_method(self):
        # All stories are mixed into one Field: with the same method name the later one would be
        # hidden silently.
        for name in vars(mounts.Mounts):
            if not name.startswith('__'):
                self.assertIs(getattr(Field, name), getattr(mounts.Mounts, name), name)


class Saving(unittest.TestCase):
    def reload(self, change=None, prepare=None, z=None, x=20, y=43, solo=False):
        """Write a real save file and load it. change(snapshot) may edit it first, to act as an
        old or broken save.
        """
        with tempfile.TemporaryDirectory() as folder:
            r = saved_room(folder)
            r.game.solo = solo
            f = r.game.field
            f.solo = solo
            f.tide_story['active'] = False
            give(f, 0, 'lapras')
            afloat(f, SAND if z is None else z, x, y)
            if prepare:
                prepare(f)
            data = saves.snapshot(r)
            if change:
                change(data)
            write_save(r.path, data)
            back = restored(r.path)
            saves.checkpoint(back)
            return f, restored(r.path).game.field

    def test_a_mount_at_the_shore_stays_in_the_water(self):
        """The friend stands right beside it on the shore: opening the save makes room for nobody on the
        water, for all the room is on land."""
        from activities.mounts import SHORE
        from world import seas
        for form in WATER:
            shores = 0
            for z in SHORE:
                f = field(form=form)
                here = [(a, b, a+dx, b+dy) for a in range(2, 62) for b in range(2, 46) for dx, dy in ((0, -1), (0, 1))
                        if seas.open_water(z, center(a, b)) and clear(center(a+dx, b+dy), z, f.walls(1, z))
                        and (a+dx, b+dy) in f.dry_land(1, z)]
                for a, b, u, v in here[::max(1, len(here)//4)]:
                    with tempfile.TemporaryDirectory() as folder:
                        r = saved_room(folder)
                        f = r.game.field
                        f.tide_story['active'] = False
                        f.flags[GYARADOS] = '试过'
                        f.panel[:] = [None, None]
                        give(f, 0, form)
                        afloat(f, z, a, b)
                        f.offline[1] = False
                        put(f, 1, z, u, v)
                        f.players[1]['pos'][1] -= (v-b)*8
                        r.save()
                        g = restored(r.path).game.field
                    where, p = (form, z, a, b), g.players[0]
                    self.assertTrue(p.get('ride'), where)
                    self.assertTrue(seas.open_water(z, p['ride']['at']), where)
                    self.assertLess(math.dist(p['pos'], center(a, b)), 1, where)
                    if not seas.open_water(z, center(u, v)):  # some of the shore is shallow water
                        self.assertIs(False, g.set_place(0, center(u, v)), where)
                        self.assertLess(math.dist(p['pos'], center(a, b)), 1, where)
                    g.grace[:], g.panel[:] = [g.now+9999]*2, [None, None]
                    far, start = 0, list(p['pos'])
                    for axis in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                        run(g, 1, axis=axis)
                        far = max(far, math.dist(start, p['pos']))
                    self.assertGreater(far, 20, where)
                    shores += 1
            self.assertGreater(shores, 12, form)

    def test_a_real_save_file_keeps_the_ride_the_walks_and_the_finds(self):
        def prepare(f):
            f.players[0]['ride']['v'] = 90
            f.seen[0]['sea:sand_drift'] = 1
            f.books[0][0]['walked'] = 87
        for z, x, y in ((SAND, 20, 43), (TOWN, 30, 43), (LAKE, 24, 24)):
            old, new = self.reload(prepare=prepare, z=z, x=x, y=y)
            p = new.players[0]
            self.assertEqual(('ride', 'lapras', 0),
                             (p['ride']['ph'], p['ride']['form'], p['ride']['v']))
            self.assertEqual((z, center(x, y), center(x, y)),
                             (p['region'], p['pos'], p['ride']['at']))
            self.assertEqual(87, new.books[0][0]['walked'])
            self.assertNotIn('sand_drift', [d['id'] for d in new.sea_finds(0)] if z == SAND else [])
            self.assertTrue(new.seen[0].get('sea:sand_drift'))
            run(new, 1, axis=(1, 0))
            self.assertGreater(new.players[0]['pos'][0], center(x, y)[0])

    def test_a_solo_save_keeps_both_on_its_back(self):
        old, new = self.reload(solo=True)
        self.assertEqual([0, 1], [p['ride']['seat'] for p in new.players])

    def test_a_save_from_before_riding_loads(self):
        def change(data):
            for p in data['players']:
                p.pop('ride', None)
                p.pop('moor', None)
            for book in data['data']['books']:
                for mon in book:
                    mon.pop('walked', None)
        def ashore(f):
            f.players[0].pop('ride')
            f.players[0].update(region=TOWN, pos=center(30, 30))
        old, new = self.reload(change, ashore)
        self.assertNotIn('ride', new.players[0])
        self.assertTrue(clear(new.players[0]['pos'], TOWN))
        run(new, .5)

    def test_a_save_that_lost_its_mount_comes_back_on_land(self):
        def change(data):
            for p in data['players']:
                p.pop('ride', None)
        old, new = self.reload(change)
        self.assertIn(cell(new.players[0]['pos']), SHORE[SAND]['main'])

    def test_the_ride_survives_a_save(self):
        f = field()
        r = afloat(f, SAND, 20, 43)
        r['v'] = 80
        players = json.loads(json.dumps(f.players))
        g = field()
        g.books, g.party = f.books, f.party
        for p, q in zip(g.players, players):
            p.update(q)
        g.load_mounts()
        self.assertEqual('ride', g.players[0]['ride']['ph'])
        self.assertEqual(0, g.players[0]['ride']['v'])
        self.assertEqual(center(20, 43), g.players[0]['pos'])
        run(g, 1, axis=(1, 0))
        self.assertGreater(g.players[0]['pos'][0], center(20, 43)[0])

    def test_bad_or_stale_rides_go_ashore(self):
        good = {}
        for change in (dict(form='pidgey'), dict(n=99), dict(at=[1, 2]), dict(at='x'), dict(seat=1),
                       dict(a=None), dict(a=float('nan')), dict(form=None)):
            f = field()
            afloat(f, SAND, 20, 43)
            f.players[0]['ride'].update(change)
            f.load_mounts()
            self.assertNotIn('ride', f.players[0], change)
            self.assertIn(cell(f.players[0]['pos']), SHORE[SAND]['main'], change)
        for junk in (5, [], 'x', {}):
            f = field()
            afloat(f, SAND, 20, 43)
            f.players[0]['ride'] = junk
            f.load_mounts()
            self.assertNotIn('ride', f.players[0])


class Names(unittest.TestCase):
    def test_the_names_of_two_riders_are_over_their_own_seats(self):
        import json
        import re
        import subprocess
        from pathlib import Path
        code = (Path(__file__).resolve().parents[1]/'web/mounts.js').read_text()
        cut = re.search(r'export (function tagSide.*?\n})', code, re.S)[1]
        out = subprocess.run(['node', '-e', """
          const side=(a,b,t=5)=>{const state=[a&&{feet:[a,90,5]},b&&{feet:[b,90,5]}], ride={ph:'ride'}
            const tagSide=new Function('state','return '+%s)(state)
            return [0,1].map(i=>tagSide([{ride},{ride}],i,t))}
          console.log(JSON.stringify([side(110,90),side(90,110),side(100,100.5),side(110,90,6),side(0,90)]))
        """ % json.dumps(cut)], capture_output=True, text=True, check=True).stdout
        self.assertEqual([[1, -1], [-1, 1], [-1, 1], [-1, 1], [-1, 1]], json.loads(out))


if __name__ == '__main__':
    unittest.main()
