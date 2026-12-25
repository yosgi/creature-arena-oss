"""Walking or riding across a signpost changes the map; no button is needed."""
import unittest
from math import dist

from activities.mount_rules import SHORE
from field.roads import inward
from field.wild import Field
from field.walking import EXIT_CLEAR
from stories.lake import CROSSED, LAPRAS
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
        self.assertGreater(strolls, 60)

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


class Island(unittest.TestCase):
    def lake(self, solo=False):
        f = game(solo)
        f.tide_story['active'] = True
        f.flags.update({'lake_first': '1', 'lake_net': '1', LAPRAS: '1'})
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
