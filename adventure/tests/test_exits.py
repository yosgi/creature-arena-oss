"""Walking or riding across a signpost changes the map; no button is needed."""
import pickle
import unittest
from itertools import product
from math import dist

from activities.mount_rules import SHORE
from field.roads import inward
from field.wild import Field
from field.walking import ALONGSIDE, EXIT_CLEAR
from stories.lake import CROSSED, LAPRAS
from stories.lake_stage import ASKED, SWUM
from test_mounts import give, put, ride, run
from test_steeds import horse, up
from world.regions import GATES, HEIGHT, LAKE_ISLAND, OUTDOORS, WIDTH, Z, cell, center, clear

RANCH, LAKE, MEADOW, TOWN, BAY = map(Z, ('ranch', 'starfall_lake', 'windmill_meadow', 'tide_town',
                                         'shipwreck_bay'))


def game(solo=False):
    return Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], solo, seed=5)


def gate(z, to):
    return next(g for g in GATES[z] if g['to'] == to)


class Exits(unittest.TestCase):
    def test_walking_across_changes_the_map_once(self):
        f = game()
        door = gate(RANCH, LAKE)
        put(f, 0, RANCH, door['x']-4, door['y'])
        put(f, 1, RANCH, door['x']-4, door['y'])
        run(f, .1)
        self.assertTrue(run(f, 4, axis=(1, 0), until=lambda: f.players[0]['region'] == LAKE))
        self.assertEqual(LAKE, f.players[1]['region'])
        # Arriving on the exit that leads back does not send anyone back.
        run(f, .6, axis=(0, 0))
        self.assertEqual(LAKE, f.players[0]['region'])
        run(f, 1.2, axis=(1, 0))
        self.assertEqual(LAKE, f.players[0]['region'])
        self.assertTrue(run(f, 4, axis=(-1, 0), until=lambda: f.players[0]['region'] == RANCH))

    def test_a_friend_lands_further_inside_and_a_sidestep_leads_nowhere(self):
        for z in range(OUTDOORS):
            for g in GATES[z]:
                if g['kind'] != 'gate' or g['ferry']:
                    continue
                f, to = game(), g['to']
                if {z, to} & set(f.roadworks):
                    continue
                f.gate_open, f.road_blocked = lambda *a: True, lambda *a: False
                put(f, 0, z, g['x'], g['y'])
                put(f, 1, z, g['x'], g['y'])
                f.cross(0, g)
                self.assertEqual([to, to], [p['region'] for p in f.players])
                (x, y), step = center(*g['landing']), inward(to, g['landing'])
                if step == (0, 0):
                    continue  # an entrance in the middle of a map
                u, v = f.players[1]['pos']
                self.assertGreater((u-x)*step[0]+(v-y)*step[1], 20, g)
                side = (-1 if u > x else 1, 0) if step[1] else (0, -1 if v > y else 1)
                run(f, .1)
                run(f, .8, 1, axis=side)
                self.assertEqual([to, to], [p['region'] for p in f.players], g)

    def test_a_door_opens_with_the_stick_still_held(self):
        """The button counts at the door, going in and coming out, while one still pushes against it."""
        f = game()
        door = next(g for g in GATES[MEADOW] if g['kind'] == 'door')
        for z, to, push in ((MEADOW, door['to'], (0, -1)), (door['to'], MEADOW, (0, 1))):
            n = next(n for n, g in enumerate(GATES[z]) if g['to'] == to)
            for i in (0, 1):
                put(f, i, z, GATES[z][n]['x'], GATES[z][n]['y'])
            run(f, 1, axis=push)
            self.assertEqual(z, f.players[0]['region'])
            f.act(0, 'interact', n)
            self.assertTrue(run(f, 1, axis=push, until=lambda: f.players[0]['region'] == to), z)

    def test_a_blocked_last_step_gives_the_stick_back(self):
        """What the button was pressed for may be out of reach after all: then the stick works again."""
        f = game()
        put(f, 0, MEADOW, 30, 22)
        put(f, 1, MEADOW, 20, 30)
        x, y = f.players[0]['pos']
        f.stop(0)
        f.walk_to[0], f.paths[0] = ([x+20, y], ('spot', 'flute')), [[x+20, y]]
        f.tick_players = lambda dt: None  # nothing gets through
        for n in range(20):
            f.now += .05
            f.act(0, 'axis', [-1, 0])
            self.assertEqual(n*.05 < .59, bool(f.walk_to[0]), n)
        self.assertIsNotNone(f.axis[0])
    def test_the_edge_of_a_road_leads_out_as_well(self):
        """A road is three cells wide; beside its middle one walked past the exit and into the trees."""
        walked = 0
        for z in range(OUTDOORS):
            for g in GATES[z]:
                step = inward(z, (g['x'], g['y']))
                if g['kind'] != 'gate' or g['ferry'] or g['name'] in ALONGSIDE or step == (0, 0) or z in Field.roadworks or g['to'] in Field.roadworks:
                    continue
                for off in (-32, 32):
                    f = game()
                    f.gate_open, f.road_blocked = lambda *a: True, lambda *a: False
                    f.seen = [dict(row, valley_enter=1) for row in f.seen]  # who enters the valley first hears its first talk
                    x, y = center(g['x'], g['y'])
                    at = [x+step[0]*72+step[1]*off, y+step[1]*72+step[0]*off]
                    ground = [clear([at[0]-step[0]*n, at[1]-step[1]*n], z, f.walls(0, z)) for n in range(0, 97, 8)]
                    if not all(ground):
                        continue
                    for i in (0, 1):
                        f.players[i].update(region=z, pos=list(at))
                    walked += 1
                    self.assertTrue(run(f, 3, axis=(-step[0], -step[1]), until=lambda: f.players[0]['region'] == g['to']), (g, off))
        self.assertGreater(walked, 20)

    def test_turning_back_at_once_works(self):
        f = game()
        door = gate(RANCH, LAKE)
        for i in (0, 1):
            put(f, i, RANCH, door['x']-4, door['y'])
        run(f, .1)
        self.assertTrue(run(f, 4, axis=(1, 0), until=lambda: f.players[0]['region'] == LAKE))
        run(f, .6, axis=(1, 0))
        self.assertTrue(run(f, 3, axis=(-1, 0), until=lambda: f.players[0]['region'] == RANCH))

    def test_walking_on_outwards_from_the_place_of_arrival_leads_back(self):
        """The road goes on past an exit; whoever turns round at once must not end at its trees."""
        for z, to in ((MEADOW, RANCH), (RANCH, MEADOW)):
            for solo in (False, True):
                f, g = game(solo), gate(z, to)
                f.gate_open, f.road_blocked = lambda *a: True, lambda *a: False
                put(f, 0, z, g['x'], g['y'])
                put(f, 1, z, g['x'], g['y'])
                f.cross(0, g)
                run(f, .1)
                out = [-n for n in inward(to, g['landing'])]
                self.assertTrue(run(f, 1.5, axis=out, until=lambda: f.players[0]['region'] == z), (z, to, solo))

    def test_a_refusal_right_after_arriving_leads_a_few_steps_inside(self):
        """The friend is far off: whoever wanted to turn round goes back to the road of this map, not to
        where they stood on the last one."""
        for z, to in ((MEADOW, RANCH), (RANCH, MEADOW), (TOWN, MEADOW), (MEADOW, TOWN)):
            f, g = game(), gate(z, to)
            f.gate_open, f.road_blocked, f.grace = lambda *a: True, lambda *a: False, [1e9, 1e9]
            step, away = inward(z, (g['x'], g['y'])), inward(to, g['landing'])
            for i in (0, 1):
                put(f, i, z, g['x']+4*step[0], g['y']+4*step[1])
            run(f, .1)
            self.assertTrue(run(f, 3, axis=[-v for v in step], until=lambda: f.players[0]['region'] == to))
            start, mate = list(f.players[0]['pos']), f.players[1]
            mate['pos'] = [mate['pos'][k]+400*away[k] for k in (0, 1)]

            def refused():
                f.pressed_at[1] = f.now
                return f.back_until[0] > f.now
            self.assertTrue(run(f, 2, axis=[-v for v in away], until=refused), (z, to))
            f.axis[0] = None
            for _ in range(200):
                f.pressed_at[1] = f.now
                f.tick(.05)
            self.assertEqual(to, f.players[0]['region'])
            self.assertLess(dist(start, f.players[0]['pos']), 60, (z, to))

    def test_turning_round_in_the_saddle_leads_back(self):
        for z, to in ((MEADOW, RANCH), (RANCH, MEADOW)):
            for on in (0, 1):  # seconds they ride on before they turn round
                g = gate(z, to)
                step, away = inward(z, (g['x'], g['y'])), inward(to, g['landing'])
                f = horse(False, z, (g['x']+6*step[0], g['y']+6*step[1]))
                put(f, 1, z, g['x']+6*step[0], g['y']+1)
                f.gate_open, f.road_blocked = lambda *a: True, lambda *a: False
                up(f)
                self.assertTrue(run(f, 4, axis=[-v for v in step], until=lambda: f.players[0]['region'] == to), (z, to))
                run(f, on, axis=[-v for v in step])
                self.assertEqual(to, f.players[0]['region'])
                self.assertTrue(run(f, 4, axis=[-v for v in away], until=lambda: f.players[0]['region'] == z), (z, to, on))
                self.assertTrue(f.players[0].get('ride'))

    def test_strolling_along_the_edge_past_an_exit_leads_nowhere(self):
        """Sliding along the outermost trees with a slanting stick, on every free row beyond the sign."""
        f, strolls = game(), 0
        f.gate_open, f.road_blocked, f.grace = lambda *a: True, lambda *a: False, [1e9, 1e9]
        for z in range(OUTDOORS):
            for g in GATES[z]:
                step = inward(z, (g['x'], g['y']))
                if g['kind'] != 'gate' or g['ferry'] or step == (0, 0) or {z, g['to']} & set(f.roadworks):
                    continue
                for way in (-1, 1):
                    along = step[1]*way, step[0]*way
                    for deep in (2, 3, 4):
                        x, y = (g[k]-6*along[n]-deep*step[n] for n, k in enumerate('xy'))
                        if not (0 <= x < WIDTH and 0 <= y < HEIGHT and clear(center(x, y), z)):
                            continue
                        for i in (0, 1):
                            put(f, i, z, x, y)
                            f.exit_used[i] = z
                        run(f, 3.5, axis=[.707*(along[n]-step[n]) for n in (0, 1)])
                        self.assertEqual(z, f.players[0]['region'], (z, g['name'], way, deep))
                        strolls += 1
        self.assertGreater(strolls, 45)  # the maps of batch 3 are closer to their edges

    def test_nobody_who_keeps_the_stick_is_sent_to_and_fro(self):
        for z in range(OUTDOORS):
            for g in GATES[z]:
                step = inward(z, (g['x'], g['y']))
                if g['kind'] != 'gate' or g['ferry'] or step == (0, 0) or {z, g['to']} & set(game().roadworks):
                    continue
                f = game()
                f.gate_open, f.road_blocked, f.grace = lambda *a: True, lambda *a: False, [1e9, 1e9]
                for i in (0, 1):
                    put(f, i, z, g['x'], g['y'])
                f.act(0, 'axis', [-v for v in step])
                f.cross(0, g)
                run(f, 2, axis=[-v for v in step])
                self.assertEqual(g['to'], f.players[0]['region'], (z, g['name']))

    def test_a_refused_exit_says_so_once(self):
        f = game()
        meadow, count = Z('windmill_meadow'), []
        door = gate(RANCH, meadow)
        f.tide_story['active'], f.gate_open = True, lambda *a: False
        self.assertTrue(f.road_blocked(RANCH, meadow), 'Snorlax sleeps there')
        put(f, 0, RANCH, door['x']+5*(1 if door['x'] < 32 else -1), door['y'])
        put(f, 1, RANCH, 32, 24)
        notice = f.notice
        f.notice = lambda i, text, *a, **k: (count.append(str(text)), notice(i, text, *a, **k))[1]
        run(f, 6, axis=(-1 if door['x'] < 32 else 1, 0))
        self.assertEqual(RANCH, f.players[0]['region'])
        self.assertEqual(1, sum('卡比兽' in text for text in count), count)

    def test_a_stop_beside_its_road_is_boarded_in_passing(self):
        f = game()
        woods = Z('fog_woods')
        stop = next(g for g in GATES[woods] if g['name'] == '雾林小火车')
        f.exit_used[0] = woods
        f.gate_open = lambda *a: True
        f.axis[0] = [-1, 0, f.now+1]
        self.assertIs(stop, f.stepped_out(0, woods, center(stop['x'], stop['y'])))

    def test_solo_takes_the_companion_along(self):
        f = game(solo=True)
        door = gate(RANCH, LAKE)
        put(f, 0, RANCH, door['x']-4, door['y'])
        put(f, 1, RANCH, door['x']-5, door['y'])
        run(f, .1)
        self.assertTrue(run(f, 4, axis=(1, 0), until=lambda: f.players[0]['region'] == LAKE))
        self.assertEqual(LAKE, f.players[1]['region'])

    def test_a_clicked_route_that_only_passes_by_stays_on_the_map(self):
        f = game()
        door = gate(TOWN, Z('evergreen_wood'))
        put(f, 0, TOWN, door['x']-3, door['y'])
        run(f, .1)
        f.act(0, 'move', center(door['x']+4, door['y']))
        run(f, 5)
        self.assertEqual(TOWN, f.players[0]['region'])
        self.assertGreater(f.players[0]['pos'][0], center(door['x']+2, 0)[0])

    def test_boats_wait_to_be_boarded(self):
        f = game()
        ferry = next(g for g in GATES[MEADOW] if g.get('ferry'))
        put(f, 0, MEADOW, ferry['x']-3, ferry['y'])
        run(f, .1)
        run(f, 2, axis=(1, 0))
        self.assertEqual(MEADOW, f.players[0]['region'])

    def test_a_closed_road_does_not_open(self):
        f = game()
        f.tide_story['active'] = True
        door = next(g for g in GATES[TOWN] if g['kind'] == 'gate' and not g['ferry']
                    and not f.gate_open(TOWN, g['to']) and not f.road_blocked(TOWN, g['to']))
        put(f, 0, TOWN, door['x'], door['y']-1)
        f.exit_used[0] = TOWN
        self.assertIsNone(f.stepped_out(0, TOWN, center(door['x'], door['y']-1)))

    def test_pushing_on_never_slips_past_a_refused_exit(self):
        """With the friend far away the exit turns a trainer back, however long they push."""
        f = game()
        door = next(g for g in GATES[RANCH] if g['to'] == LAKE)
        put(f, 0, RANCH, door['x']-5, door['y'])
        put(f, 1, RANCH, door['x']-20, door['y'])
        run(f, .1)
        furthest = back = 0
        for _ in range(160):
            f.act(0, 'axis', [1, 0])  # as a held stick arrives, again and again
            run(f, .05)
            x = f.players[0]['pos'][0]
            back, furthest = max(back, furthest-x), max(furthest, x)
        self.assertEqual(RANCH, f.players[0]['region'])
        self.assertLess(furthest, center(door['x'], door['y'])[0])
        self.assertGreater(back, 12, 'really walks back')
        put(f, 1, RANCH, door['x']-6, door['y'])
        run(f, 3, axis=(1, 0))
        self.assertEqual([LAKE, LAKE], [p['region'] for p in f.players])

    def test_every_exit_leads_there_and_back(self):
        """Landing on the far side never bounces, and one step away the way back is armed."""
        f = game()
        for z, gates in enumerate(GATES):
            for g in gates:
                if g['kind'] != 'gate' or g['ferry']:
                    continue
                f.exit_used[0] = z
                dx, dy = inward(z, (g['x'], g['y']))
                f.paths[0], f.axis[0] = [], [-dx, -dy, f.now+1]
                if not f.gate_open(z, g['to']):
                    continue
                self.assertIs(g, f.stepped_out(0, z, center(g['x'], g['y'])), g['name'])
                self.assertIsNone(f.stepped_out(0, g['to'], center(*g['landing'])))
                x, y = center(*g['landing'])
                self.assertIsNone(f.stepped_out(0, g['to'], (x, y+EXIT_CLEAR-1)))


class Brought(unittest.TestCase):
    """A friend who is taken along and keeps the stick held does not take both back."""
    def test_every_exit_waits_until_the_friend_lets_go(self):
        tried, start = 0, pickle.dumps(game())
        for z in range(OUTDOORS):
            for g in GATES[z]:
                if g['kind'] != 'gate' or g['ferry']:
                    continue
                for who, how in ((0, 'stop'), (0, 'turn'), (1, 'stop')):
                    f = pickle.loads(start)
                    f.gate_open = lambda *a: True
                    f.grace[:] = [f.now+9999]*2
                    friend, to = 1-who, g['to']
                    for i in (0, 1):
                        put(f, i, z, g['x'], g['y'])
                    back = next(q for q in GATES[to] if q['to'] == z)
                    x, y = center(back['x'], back['y'])
                    dx, dy = inward(to, (back['x'], back['y'])) if back['kind'] == 'gate' else (0, 0)
                    if not (dx or dy):
                        continue  # a path in the middle of the map has no side
                    f.act(friend, 'axis', [-dx, -dy])
                    f.cross(who, g)
                    if [p['region'] for p in f.players] != [to, to] or back['ferry']:
                        continue
                    tried += 1
                    f.act(friend, 'axis', [0, 0, 1])
                    run(f, .5)
                    clear_of = [x+dx*(EXIT_CLEAR+20), y+dy*(EXIT_CLEAR+20)]
                    for _ in range(3):
                        f.players[friend]['pos'] = clear_of[:]
                        run(f, .6, friend, axis=(-dx, -dy))
                    f.players[friend]['pos'] = [x, y]
                    run(f, .1, friend, axis=(-dx, -dy))
                    self.assertEqual([to, to], [p['region'] for p in f.players], (z, to, how))
                    f.panel = [None, None]  # a story that begins here
                    f.act(friend, 'axis', [0, 0] if how == 'stop' else [dy, dx])
                    f.players[friend]['pos'] = clear_of[:]
                    run(f, .1)
                    f.act(friend, 'axis', [-dx, -dy])
                    run(f, .1)
                    f.players[friend]['pos'] = [x, y]
                    run(f, .1, friend, axis=(-dx, -dy))
                    self.assertEqual(z, f.players[friend]['region'], (z, to, how))
        self.assertGreater(tried, 20)

    def at_the_lake_road(self):
        """Both stand at the way from the ranch to the lake."""
        f, g = game(), gate(RANCH, LAKE)
        f.gate_open = lambda *a: True
        f.grace[:] = [f.now+9999]*2
        for i in (0, 1):
            put(f, i, RANCH, g['x'], g['y'])
        return f, g

    def test_another_exit_opens_with_the_stick_held(self):
        for g in GATES[LAKE]:
            dx, dy = inward(LAKE, (g['x'], g['y'])) if g['kind'] == 'gate' and not g['ferry'] else (0, 0)
            if not (dx or dy):
                continue
            f, way = self.at_the_lake_road()
            f.act(1, 'axis', [-dx, -dy])
            f.cross(0, way)
            f.act(1, 'axis', [0, 0, 1])
            run(f, 1.5)
            f.panel = [None, None]
            x, y = center(g['x'], g['y'])
            f.players[1]['pos'] = [x+dx*(EXIT_CLEAR+20), y+dy*(EXIT_CLEAR+20)]
            f.players[0]['pos'] = f.players[1]['pos'][:]
            left = run(f, 3, 1, axis=(-dx, -dy), until=lambda: f.players[1]['region'] != LAKE)
            self.assertEqual(g['to'] != RANCH, left, g['to'])

    def test_a_journey_by_signpost_or_lift_is_ones_own(self):
        for go in (lambda f: f.warp_go(1, RANCH), lambda f: f.town_lift(1, 1)):
            f, way = self.at_the_lake_road()
            f.cross(0, way)
            self.assertTrue(f.was_brought(1, RANCH))
            go(f)
            self.assertNotEqual(LAKE, f.players[1]['region'])
            self.assertEqual([None, None], f.brought_from)

    def test_odd_numbers_of_the_stick_are_dropped(self):
        f, _ = self.at_the_lake_road()
        f.act(0, 'axis', [.5, .5])
        for odd in ([float('inf'), 0], [float('nan'), 0], [10**400, 0], [2, 0], [True, 0], ['1', 0], [1], None, {}):
            f.act(0, 'axis', odd)
            f.tick(.05)
            self.assertEqual([.5, .5], f.stick[0], odd)

    def test_who_crossed_by_themselves_may_turn_round_with_the_stick_held(self):
        f, g = game(), gate(RANCH, LAKE)
        f.gate_open = lambda *a: True
        back = gate(LAKE, RANCH)
        dx, dy = inward(LAKE, (back['x'], back['y']))
        put(f, 0, RANCH, g['x'], g['y'])
        put(f, 1, RANCH, g['x'], g['y'])
        f.act(0, 'axis', [dx, dy])
        f.cross(0, g)
        x, y = center(back['x'], back['y'])
        f.players[0]['pos'] = [x+dx*(EXIT_CLEAR+4), y+dy*(EXIT_CLEAR+4)]
        run(f, .1, axis=(dx, dy))
        self.assertTrue(run(f, 3, axis=(-dx, -dy), until=lambda: f.players[0]['region'] == RANCH))


class Mats(unittest.TestCase):
    """The way out of a house: over the mat and on, or with the button as before."""
    def inside(self, z, solo=False, gap=0):
        f, g = game(solo), next(g for g in GATES[z] if g['kind'] == 'exit')
        f.gate_open = lambda *a: True
        put(f, 0, z, g['x'], g['y']-1)
        put(f, 1, z, g['x'], g['y']-1-gap)
        run(f, .1)
        return f, g

    def test_every_room_is_left_by_walking_on_over_its_mat(self):
        for z in range(OUTDOORS, len(GATES)):
            for solo in (False, True):
                f, g = self.inside(z, solo)
                self.assertTrue(run(f, 1.5, axis=(0, 1), until=lambda: f.players[0]['region'] == g['to']), (z, solo))
                self.assertEqual([g['to']]*2, [p['region'] for p in f.players], z)
                if g['to'] < OUTDOORS:  # and the stick, still held, leads nowhere else
                    run(f, .5, axis=(0, 1))
                    self.assertEqual(g['to'], f.players[0]['region'], z)

    def test_standing_on_the_mat_or_walking_along_the_wall_leads_nowhere(self):
        f, g = self.inside(Z('room.bakery'))
        f.players[0]['pos'] = center(g['x'], g['y'])
        run(f, 1)
        for axis in ((.9, .5), (-1, 0), (0, -1)):
            f.players[0]['pos'] = [center(g['x'], g['y'])[0], center(g['x'], g['y'])[1]+7]
            run(f, .4, axis=axis)
            self.assertEqual(Z('room.bakery'), f.players[0]['region'], axis)

    def test_who_turns_round_on_the_way_in_or_out_is_let_through_once(self):
        f, g = self.inside(Z('room.bakery'))
        door = next(d for d in GATES[g['to']] if d['to'] == Z('room.bakery'))
        f.cross(0, g)
        f.cross(0, door)
        run(f, .1)
        seen = [f.players[0]['region']]
        for _ in range(60):  # three seconds with the stick held
            run(f, .05, axis=(0, 1))
            if f.players[0]['region'] != seen[-1]:
                seen.append(f.players[0]['region'])
        self.assertEqual([Z('room.bakery'), g['to']], seen)

    def test_a_friend_brought_in_with_the_stick_held_stays_inside(self):
        seen = []
        for z in range(OUTDOORS, len(GATES)):
            g = next(g for g in GATES[z] if g['kind'] == 'exit')
            if g['to'] >= OUTDOORS:
                continue
            f = game()
            f.gate_open = lambda *a: True
            door = next(d for d in GATES[g['to']] if d['to'] == z)
            put(f, 0, g['to'], door['x'], door['y'])
            put(f, 1, g['to'], door['x'], door['y'])
            f.cross(0, door)
            if f.players[0]['region'] != z:
                continue  # the story still keeps this door shut
            seen.append(z)
            f.players[1]['pos'] = center(g['x'], g['y'])  # as in a narrow room
            run(f, .3, 1, axis=(0, 1))
            f.act(1, 'axis', [0, 0, 1])  # the picture is dark, the key still down
            run(f, .5)
            for _ in range(4):
                run(f, .5, 1, axis=(0, 1))
                self.assertEqual([z, z], [p['region'] for p in f.players], z)
                f.players[1]['pos'] = center(g['x'], g['y'])
            f.players[1]['pos'] = center(g['x'], g['y'])
            run(f, 1, 1, axis=(0, 0))
            self.assertTrue(run(f, 2, 1, axis=(0, 1), until=lambda: f.players[1]['region'] == g['to']), z)
        self.assertIn(52, seen)
        self.assertGreater(len(seen), 10)

    def test_who_walks_in_with_the_stick_held_lets_go_of_it_once(self):
        for z, solo, how in product((Z('room.bakery'), 52), (False, True), ('stop', 'turn', 'gone')):
            f, g = self.inside(z, solo)
            out = next(d for d in GATES[g['to']] if d['to'] == z)
            f.cross(0, g)
            run(f, .5, axis=(0, 1))
            f.cross(0, out)
            del f.gate_open
            f = pickle.loads(pickle.dumps(f))
            f.gate_open = lambda *a: True
            run(f, 3, axis=(0, 1))
            self.assertEqual(z, f.players[0]['region'], (z, solo, how))
            if how == 'stop':
                f.act(0, 'axis', [0, 0])
            elif how == 'turn':
                run(f, .2, axis=(-1, 0))  # another key of the four
            else:
                f.set_presence([True, False])
                f.set_presence([False, False])
            f.players[0]['pos'] = center(g['x'], g['y'])
            run(f, .1)
            self.assertTrue(run(f, 1, axis=(0, 1), until=lambda: f.players[0]['region'] == g['to']), (z, solo, how))

    def test_a_friend_far_away_in_the_room_is_asked_first(self):
        z = Z('room.sprout_lobby')
        f, g = self.inside(z, gap=0)
        f.players[1]['pos'] = [f.players[0]['pos'][0], f.players[0]['pos'][1]-7*24]
        f.pressed_at = [f.now, f.now]
        asked = []
        for _ in range(100):
            run(f, .05, axis=(0, 1))
            told = f.departing_view(1)
            if told and told['ticket'] not in asked:
                asked.append(told['ticket'])
        self.assertEqual([z, z], [p['region'] for p in f.players])
        self.assertEqual(1, len(asked))
        f.act(1, 'along', [asked[0], True])
        self.assertEqual([g['to']]*2, [p['region'] for p in f.players])


class Island(unittest.TestCase):
    def lake(self, solo=False):
        f = game(solo)
        f.tide_story['active'] = True
        # The rescue is over to its last word, or its talks would open in the middle of the ride.
        f.flags.update({'lake_first': '1', 'lake_net': '1', 'lake_freed': '1', SWUM: '1', ASKED: '1', LAPRAS: '1'})
        give(f, 0, 'lapras')
        f.seen[0]['caught:'+LAPRAS] = True
        return f

    def cross(self, f, both):
        put(f, 0, LAKE, 33, 29)
        put(f, 1, LAKE, 33, 29)
        ride(f)
        if both and not f.solo:
            f.act(1, 'interact', {'ride': 'join'})
            self.assertTrue(run(f, 3, until=lambda: f.players[1].get('ride', {}).get('ph') == 'ride'))
        goal = center(LAKE_ISLAND[0], LAKE_ISLAND[1])
        f.act(0, 'move', goal)
        self.assertTrue(run(f, 12, until=lambda: f.land_spot(0, f.players[0]['ride']['at'])
                            in SHORE[LAKE]['story']), f.players[0])
        f.act(0, 'interact', {'ride': 'off'})
        run(f, 1.5)

    def test_both_riders_reach_the_island_and_get_back_on(self):
        f = self.lake()
        self.cross(f, True)
        for i in (0, 1):
            self.assertNotIn('ride', f.players[i])
            self.assertIn(cell(f.players[i]['pos']), SHORE[LAKE]['story'])
        self.assertIn(CROSSED, f.flags)
        run(f, 3)  # the friend without a mount is not taken away
        self.assertIn(cell(f.players[1]['pos']), SHORE[LAKE]['story'])
        ride(f)
        f.act(1, 'interact', {'ride': 'join'})
        run(f, 2)
        self.assertEqual('ride', f.players[1]['ride']['ph'])

    def test_lapras_comes_from_the_box_when_the_team_is_full(self):
        f = self.lake()
        lapras = next(n for n, m in enumerate(f.books[0]) if m['form'] == 'lapras')
        f.party[0].remove(lapras)
        self.cross(f, True)
        self.assertIn(cell(f.players[0]['pos']), SHORE[LAKE]['story'])

    def test_solo_reaches_it_too(self):
        f = self.lake(solo=True)
        self.cross(f, True)
        self.assertIn(cell(f.players[0]['pos']), SHORE[LAKE]['story'])

    def test_left_alone_there_a_boat_takes_you_home(self):
        f = self.lake()
        self.cross(f, True)
        put(f, 0, RANCH, 32, 24)
        run(f, .2)
        self.assertNotIn(cell(f.players[1]['pos']), SHORE[LAKE]['story'])


if __name__ == '__main__':
    unittest.main()
