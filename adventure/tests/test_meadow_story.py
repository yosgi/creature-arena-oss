"""Windmill Meadow: pushing Snorlax, the ways to wake it, where it goes, the flour and the people."""
import unittest
from math import dist
from unittest import mock
from unittest.mock import patch

from activities.life import HOUR
from field import population, spacing
from reading import read_all
from rooms.session import Adventure
from stories.meadow_data import BODY, AWAKE, BOTH_RESULTS, CART_CELLS, CROWD_TIME, PAGE_TIME, HANDS, HELLO, LEFT_ALONE, LEFT_AT_ONCE, MEADOW, NAPS, PAT_AT, RANCH, SHOW, SHUT, \
    SHUT_CELLS, WAITS_AT
from stories.meadow_flour import FLOUR, beside_gate
from stories.meadow_folk import DAYS, DUO, LINES, MAILI, MAILI_BED, PU, SHU, SHU_MILL
from stories.ranch import FRAUD
from world import places
from world.places import SPOTS
from world.regions import GATES, cell, center, clear, route


def spread_once(z, n, rng, rows={}):
    """The places of the wild partners. Only those of the meadow differ from game to game here: to lay
    out the other 26 maps took nearly all the time of these tests."""
    if z == MEADOW:
        return spacing.spread(z, n, rng)
    if (z, n) not in rows:
        rows[z, n] = spacing.spread(z, n, rng)
    return [list(at) for at in rows[z, n]]


def game(solo=False):
    g = Adventure()
    g.players[0]['name'], g.players[1]['name'] = '甲', '乙'
    g.solo = solo
    g.open_picker()
    with patch.object(population, 'spread', spread_once):
        for i in range(1 if solo else 2):
            g.choose(i, [i])
    f = g.field
    f.panel = [None, None]
    clock(f, 9)
    for i in range(2):
        f.players[i].update(region=MEADOW, pos=center(52, 23+i))
    f.grace = [f.now+1e6]*2  # no wild partner interferes
    f.tick(.05)
    f.unseen = [0, 0]  # both see where they are
    return f


def clock(f, hour):
    f.life.offset += (hour-f.life.hour(f.now)) % 24*HOUR


def run(f, seconds, until=None):
    for _ in range(int(seconds/.1)):
        f.tick(.1)
        if until and until():
            return True
    return False


def told(f, i=0):
    """Until the page about the open lane comes: first everybody watches Snorlax go."""
    return run(f, 12, lambda: bool(f.panel[i] and f.panel[i][0] == 'meadow_result'))


def ids(f, i):
    return {s['id'] for s in f.road_actions(i, f.players[i]['region'])}


def wake(f, way):
    """Everything from the choice to Snorlax's new place, as two people would play it."""
    f.panel = [None, None]
    if way == 'fight':
        f.begin_trial(0, 'road', False)
        f.finish_trial(f.fights[0], 'A')
        for i in range(2):
            if f.results[i]:
                f.act(i, 'ok', None)
        return
    f.flags['flute'] = '1'
    f.life.bags[0]['bread'] = 1
    f.road_solve(0, 'road', 'snack' if way == 'bread' else 'help')


def let_go(f):
    """Both lose their connection for a moment, one after the other: the scene no longer keeps them there."""
    for i in range(2):
        f.offline[i] = True
        f.tick(.05)
        f.offline[i] = False


class Road(unittest.TestCase):
    def test_every_way_ends_with_snorlax_somewhere_else_and_flour_at_the_ranch(self):
        for solo in (False, True):
            for way in ('fight', 'bread', 'flute'):
                with self.subTest(way=way, solo=solo):
                    f = game(solo)
                    wake(f, way)
                    self.assertEqual(way, f.road_way())
                    self.assertFalse(f.road_ready())
                    self.assertTrue(set(BODY) <= set(f.walls(0, MEADOW)))
                    self.assertTrue(run(f, 60, f.road_ready))
                    self.assertTrue(told(f))
                    self.assertFalse(set(BODY) & set(f.walls(0, MEADOW)))
                    read_all(f)
                    f.panel = [None, None]
                    self.assertTrue(run(f, 60, lambda: f.mead_walk is None))
                    spot = next(s for s in f.locations(MEADOW) if s['id'] == 'road')
                    x, y = NAPS[way]
                    self.assertEqual((x-1, y), (spot['x'], spot['y']))
                    self.assertTrue(run(f, 60, lambda: FLOUR in f.flags))
                    run(f, .5)
                    self.assertEqual(RANCH, f.life.residents[5].z)
                    self.assertIn('mead_cart', {s['id'] for s in f.locations(RANCH)})

    def test_snorlax_walks_through_nobody_and_no_page_covers_it(self):
        # Boxes of the pictures on the ground: x to both sides, above, below.
        def box(pos, wide, high, low):
            return pos[0]-wide, pos[1]-high, pos[0]+wide, pos[1]+low
        for solo in (False, True):
            for way in ('fight', 'bread', 'flute'):
                with self.subTest(way=way, solo=solo):
                    f = game(solo)
                    run(f, 9)
                    wake(f, way)
                    self.assertTrue(run(f, 60, lambda: f.mead_walk))
                    self.assertFalse(any(f.mead_go))  # they have already made room
                    met = set()
                    while f.mead_walk:
                        f.tick(.05)
                        self.assertFalse(f.panel[0] and f.snorlax_passes(0))
                        at = f.mead_walk and f.mead_walk_point()
                        if not at:
                            continue
                        a = box(at[0], 42, 100, 8)
                        for name, pos in (('A', f.players[0]['pos']), ('B', f.players[1]['pos']),
                                          ('xiaosui', f.life.residents[5].pos)):
                            b = box(pos, 9, 33, 2)
                            if a[0] < b[2] and b[0] < a[2] and a[1] < b[3] and b[1] < a[3]:
                                met.add(name)
                    self.assertEqual(set(), met)

    def test_both_do_their_part_and_a_pause_does_not_stop_the_scene(self):
        f = game()
        wake(f, 'flute')
        verbs = [next(s['verb'] for s in f.road_actions(i, MEADOW) if s['id'] == 'mead_hand') for i in (0, 1)]
        self.assertNotEqual(*verbs)
        self.assertEqual(1, f.road_move['n'])
        run(f, 1)
        f.act(1, 'site', 'mead_hand')
        self.assertEqual(2, f.road_move['n'])
        f.act(1, 'site', 'mead_hand')  # too fast
        self.assertEqual(2, f.road_move['n'])
        self.assertTrue(run(f, 40, lambda: f.road_move['phase'] == 'show'))
        self.assertGreaterEqual(f.road_move['n'], HANDS)
        self.assertTrue(f.held(0) and f.held(1))
        run(f, SHOW['flute']+.3)
        self.assertTrue(f.held(0) and f.held(1))  # they look until it lies down
        self.assertTrue(run(f, 9, lambda: not f.held(0) and not f.held(1)))
        self.assertIsNone(f.mead_walk)

    def test_leaving_during_the_scene_opens_the_road(self):
        f = game()
        wake(f, 'bread')
        for p in f.players:
            p.update(region=0, pos=center(30, 30))
        run(f, 2)
        self.assertTrue(f.road_ready())
        self.assertIn(FLOUR, f.flags)

    def test_a_save_in_the_middle_of_the_scene_has_an_open_road(self):
        f = game()
        wake(f, 'flute')
        f.init_road()
        self.assertTrue(f.road_ready())
        self.assertEqual('flute', f.road_way())

    def test_old_saves_without_a_way(self):
        f = game()
        f.flags['road'] = '1'
        self.assertEqual('fight', f.road_way())
        f.players[0]['pos'] = center(*NAPS['fight'])
        f.load_meadow()
        self.assertTrue(clear(f.players[0]['pos'], MEADOW, f.walls(0, MEADOW)))

    def test_nobody_is_shut_in_by_snorlax_or_the_cart(self):
        f = game()
        for flags in ({}, *({'road': '1', 'road_method': way} for way in NAPS)):
            f.flags.update(flags)
            walls = f.road_walls(MEADOW)
            for goal in ((5, 24), (32, 6), (32, 40), (47, 33)):
                self.assertTrue(route(center(52, 24), center(*goal), MEADOW, travel=True, blocked=walls), (flags, goal))
            way = route(center(52, 24), center(59, 24), MEADOW, travel=True, blocked=walls)
            self.assertEqual('road' in f.flags, bool(way))

    def test_lost_battle_changes_nothing_but_the_words(self):
        f = game(True)
        said = set()
        for _ in range(3):
            f.panel, f.words = [None, None], [[], []]
            f.begin_trial(0, 'road', False)
            f.finish_trial(f.fights[0], 'B')
            f.close_result(0)
            self.assertNotIn('road', f.flags)
            said.add(str(f.words[0] or f.actions(0)))
        self.assertGreater(len(said), 1)


class Crowd(unittest.TestCase):
    """Whoever is there when Snorlax is woken stands and watches until the scene is over."""
    def scene(self, way, friend=(50, 26)):
        f = game()
        f.players[0]['pos'], f.players[1]['pos'] = center(52, 23), center(*friend)
        self.sees(f)
        wake(f, way)
        return f

    def sees(self, f):
        """The pictures of both are open where they are now."""
        run(f, .2)
        f.unseen = [0, 0]

    def pushes(self, f, i, stick=(-1, 0)):
        """Whether this trainer gets anywhere with the stick or a place on the map."""
        led, before = f.mead_go[i], list(f.players[i]['pos'])
        f.act(i, 'move', [int(v) for v in center(45, 26)])
        f.act(i, 'axis', list(stick))
        run(f, .15)
        return dist(before, f.players[i]['pos']) > 1 and not (led or f.mead_go[i])  # led to their place

    def test_both_stand_until_it_is_over_and_walk_at_once_after_it(self):
        for way in ('fight', 'bread', 'flute'):
            f = self.scene(way)
            begin = f.now
            self.assertEqual([0, 1], f.mead_crowd['seats'])
            while f.crowd_watches():
                offered = {s['id'] for i in (0, 1) for s in f.road_actions(i, MEADOW)}
                self.assertLessEqual(offered, {'mead_hand'}, way)
                walked = self.pushes(f, 0) or self.pushes(f, 1)
                self.assertFalse(walked and f.crowd_watches(), (way, f.road_move))
            # With nobody pressing anything: seven seconds more than the scene itself.
            self.assertLess(f.now-begin, 26, way)
            self.assertEqual(['meadow_result']*2, [p[0] for p in f.panel], way)
            pos = [list(p['pos']) for p in f.players]
            f.tick(.5)
            for was, p in zip(pos, f.players):  # nothing they pressed comes afterwards but the end of a step
                self.assertLessEqual(dist(was, p['pos']), 24, way)
            pos = [list(p['pos']) for p in f.players]
            f.tick(.5)
            self.assertEqual(pos, [p['pos'] for p in f.players])
            f.panel = [None, None]
            f.tick(.05)
            self.assertIsNone(f.mead_crowd)
            f.act(0, 'axis', [-1, 0])
            f.tick(.1)
            self.assertGreater(dist(pos[0], f.players[0]['pos']), 3, way)

    def test_it_lets_go_in_any_case(self):
        f = self.scene('flute')
        while f.now-f.road_move['start'] < 40 and f.mead_crowd:
            f.road_move['at'] = f.now  # it never gets any further
            f.tick(.1)
        self.assertLess(f.now-f.road_move['start'], CROWD_TIME+1)
        self.assertTrue(self.pushes(f, 1))

    def test_who_loses_the_connection_leaves_and_the_other_one_goes_on(self):
        f = self.scene('bread')
        run(f, 2)
        f.offline[1] = True
        f.tick(.1)
        self.assertEqual([0], f.view(0)['trip']['mead']['crowd'])
        self.assertFalse(self.pushes(f, 0))
        self.assertTrue(run(f, 60, lambda: not f.crowd_watches()))

    def test_a_friend_far_away_walks_and_whoever_comes_near_stays(self):
        f = self.scene('flute', (34, 26))
        self.assertEqual([0], f.mead_crowd['seats'])
        self.assertTrue(self.pushes(f, 1))
        self.assertFalse(self.pushes(f, 0))
        f.players[1]['pos'] = center(44, 26)
        self.sees(f)
        run(f, .2)
        self.assertEqual([0, 1], f.mead_crowd['seats'])
        self.assertFalse(self.pushes(f, 1))
        self.assertTrue(run(f, 40, lambda: f.panel[0] and f.panel[1]))

    def test_nobody_joins_in_the_last_second(self):
        f = self.scene('fight', (34, 26))
        self.assertTrue(run(f, 60, lambda: f.road_lies()))
        self.assertTrue(f.crowd_watches())
        f.players[1]['pos'] = center(48, 26)
        self.sees(f)
        self.assertEqual([0], f.mead_crowd['seats'])
        self.assertTrue(self.pushes(f, 1))

    def test_one_alone_walks_as_soon_as_the_road_is_open(self):
        for way in ('bread', 'flute'):
            f = self.scene(way, (34, 26))
            self.assertTrue(run(f, 60, lambda: not f.road_move))
            self.assertFalse(f.held(0), way)
            self.assertIsNone(f.mead_crowd)

    def test_who_comes_back_reads_about_it_once(self):
        for way in ('bread', 'flute', 'fight'):
            for back in (.1, 1, 3):
                f, opened = self.scene(way), []
                real = f.tide_open
                f.tide_open = lambda i, key, *a, **k: (opened.append((i, key)), real(i, key, *a, **k))[1]
                self.assertTrue(run(f, 60, lambda: f.road_move['phase'] == 'show'))
                run(f, 1)
                f.offline[1] = True
                self.assertTrue(run(f, 60, lambda: not f.road_move))
                run(f, back)
                f.offline[1], f.unseen[1] = False, 0
                for _ in range(12):  # each time they have read it
                    run(f, 2)
                    f.panel = [None, None]
                self.assertEqual([1, 1], [opened.count((i, 'meadow_result')) for i in (0, 1)], (way, back))

    def test_a_page_read_meanwhile_is_no_part_of_its_time(self):
        f = self.scene('flute')
        f.tide_open(1, 'flute')
        begin = f.now
        self.assertTrue(run(f, 60, lambda: f.road_move['phase'] == 'show'))
        self.assertTrue(PAGE_TIME < f.now-begin < PAGE_TIME+10)  # the friend is not kept waiting for ever
        self.assertEqual([0, 1], f.mead_crowd['seats'])
        self.assertTrue(run(f, 60, lambda: not f.road_move))
        self.assertEqual([0, 1], f.mead_crowd['seats'])  # to the end

    def test_nobody_loses_the_page_they_read(self):
        f = game()
        f.players[0]['pos'], f.players[1]['pos'] = center(52, 23), center(50, 26)
        page = f.tide_open(1, 'flute') or f.panel[1]
        f.flags['flute'] = '1'
        f.road_solve(0, 'road', 'help')
        self.assertTrue(page)
        self.assertEqual(page, f.panel[1])
        self.assertFalse(self.pushes(f, 1))


class Push(unittest.TestCase):
    def test_pushing_never_works_and_is_different_each_time(self):
        f = game()
        seen = []
        for _ in range(3):
            f.players[0].update(pos=center(53, 23))
            self.assertIn('mead_push', ids(f, 0))
            f.act(0, 'site', 'mead_push')
            self.assertTrue(f.held(0))
            run(f, 2)
            self.assertTrue(f.held(0))  # a friend is near and may still join in
            run(f, 1.6)  # the few steps to its side included
            seen.append(f.mead_react['kind'])
            run(f, 4)  # a few steps under the paw and a pat take longest
            self.assertTrue(clear(f.players[0]['pos'], MEADOW, f.walls(0, MEADOW)))
            self.assertFalse(f.held(0))
        self.assertEqual(3, len(set(seen)))
        self.assertNotIn('road', f.flags)

    def test_nobody_waits_for_a_friend_far_away(self):
        f = game()
        f.players[0].update(pos=center(53, 23))
        f.players[1].update(pos=center(20, 30))
        f.act(0, 'site', 'mead_push')
        run(f, 2)
        self.assertIsNotNone(f.mead_react)

    def test_a_pat_goes_to_one_after_the_other_right_under_the_paw(self):
        for solo in (False, True):
            f = game(solo)
            for i in range(2):
                f.players[i].update(pos=center(53, 23+i))
            f.mead_pushes = [0, BOTH_RESULTS.index('pat')]
            f.act(0, 'site', 'mead_push')
            f.act(1, 'site', 'mead_push')
            self.assertTrue(run(f, 6, lambda: f.mead_pat))
            order = []
            for _ in range(200):
                f.tick(.05)
                if not f.mead_pat:
                    break
                kind, at, seat = f.road_view(0, MEADOW)['mead']['react']
                self.assertEqual(('pat', f.mead_pat['seats'][0]), (kind, seat))
                self.assertFalse({'mead_push'} & ids(f, 0))
                self.assertTrue(f.held(seat))
                if at:  # False on the way there
                    self.assertLess(dist(f.players[seat]['pos'], PAT_AT), 2)
                    self.assertGreater(dist(f.players[1-seat]['pos'], PAT_AT), 30)  # nobody in between
                    if seat not in order:
                        order.append(seat)
            self.assertEqual([1, 0], order)
            self.assertFalse(f.held(0) or f.held(1))
            for p in f.players:
                self.assertTrue(clear(p['pos'], MEADOW, f.walls(0, MEADOW)))

    def test_a_pat_ends_when_somebody_leaves_or_it_wakes_up(self):
        for leave in (lambda f: f.offline.__setitem__(1, True), lambda f: f.players[1].update(region=RANCH),
                      lambda f: f.road_solve(0, 'road', 'help')):
            f = game()
            f.flags['flute'] = '1'
            for i in range(2):
                f.players[i].update(pos=center(53, 23+i))
            f.mead_pushes = [0, BOTH_RESULTS.index('pat')]
            f.act(0, 'site', 'mead_push')
            f.act(1, 'site', 'mead_push')
            self.assertTrue(run(f, 6, lambda: f.mead_pat))
            leave(f)
            self.assertTrue(run(f, 5, lambda: not f.mead_pat))
            self.assertFalse(f.pushing(0) or f.pushing(1))

    def test_together_it_rolls_over_and_back(self):
        for solo in (False, True):
            f = game(solo)
            for i in range(2):
                f.players[i].update(pos=center(53, 23+i))
            f.act(0, 'site', 'mead_push')
            f.tick(.05)
            lane = next(q for q in f.view(1)['trip']['spots'] if q['id'] == 'road')
            self.assertTrue(lane['roadMoving'])
            if not solo:
                self.assertEqual({'mead_push'}, ids(f, 1))
                run(f, 2)  # time to read "push together" and press
                f.act(1, 'site', 'mead_push')
            run(f, 1.8)
            self.assertEqual('roll', f.mead_react['kind'])
            self.assertIn('mead_pushed', f.flags)
            run(f, 3)
            for p in f.players:
                self.assertTrue(clear(p['pos'], MEADOW, f.walls(0, MEADOW)))

    def test_belly_as_a_trampoline(self):
        f = game()
        f.flags.update(road='1', road_method='bread', mead_flour='0')
        x, y = NAPS['bread']
        f.players[0].update(pos=center(x+1, y+1))
        self.assertIn('mead_belly', ids(f, 0))
        f.act(0, 'site', 'mead_belly')
        self.assertTrue(f.held(0))
        run(f, 1)
        self.assertEqual(set(), ids(f, 0))  # nothing is offered in the air
        run(f, 4)
        self.assertFalse(f.held(0))
        self.assertTrue(clear(f.players[0]['pos'], MEADOW, f.walls(0, MEADOW)))

    def test_a_closed_road_says_why_until_it_opens(self):
        f = game()
        self.assertEqual(['shut_west', 'shut_north', 'shut_ferry'], f.view(0)['trip']['mead']['shut'])
        for way, (to, x, y, _, words) in SHUT.items():
            # The cell of a closed gate is a wall: one looks from beside it.
            u, v = {'shut_west': (5, 24), 'shut_north': (32, 6), 'shut_ferry': (46, 32)}[way]
            f.players[0]['pos'] = center(u, v)
            self.assertTrue(clear(center(u, v), MEADOW, f.walls(0, MEADOW)), way)
            self.assertFalse(set(SHUT_CELLS.get(way, ())) - set(f.walls(0, MEADOW)))
            self.assertIn(way, ids(f, 0))
            f.act(0, 'site', way)
            self.assertIn(words, f.notices[0])
            gate = next(g for g in GATES[MEADOW] if g['to'] == to)
            self.assertLessEqual(dist((x, y), (gate['x'], gate['y'])), 1)
        open_ = f.story_regions() | {to for to, *_ in SHUT.values()}
        with mock.patch.object(f, 'story_regions', lambda: open_):
            self.assertEqual([], f.shut_roads())
            self.assertFalse(set(SHUT) & ids(f, 0))
            self.assertFalse({c for cells in SHUT_CELLS.values() for c in cells} & set(f.walls(0, MEADOW)))

    def test_the_journal_leads_east_to_the_ranch(self):
        f = game()
        f.seen[0]['tide'] = f.seen[1]['tide'] = '胜利'
        def goal():
            g = f.view(0)['goal']
            return g['id'], g['name'], g['z']
        self.assertEqual(('road', '去牧场的路', MEADOW), goal())
        f.flags['meadow_met'] = '1'
        self.assertEqual(('road', '挡路的卡比兽', MEADOW), goal())
        f.flags[f'mead_news:{PU}:asleep'] = '1'
        self.assertEqual(('flute', '蒲爷爷的笛子', MEADOW), goal())
        f.flags.update(road='1', road_method='bread', mead_flour='0')
        self.assertEqual((FRAUD, '牧场', RANCH), goal())
        self.assertEqual('麦田小径', GATES[MEADOW][f.view(0)['goal']['via']]['name'])
        f.players[0].update(region=RANCH, pos=center(5, 24))
        self.assertEqual((FRAUD, '牧场', RANCH), goal())
        f.flags[FRAUD] = '1'
        f.players[0].update(region=MEADOW, pos=center(40, 24))
        self.assertEqual('wind', goal()[0])

    def test_it_does_not_wait_for_ever_for_two_who_went_away(self):
        for way in ('bread', 'flute'):
            f = game()
            wake(f, way)
            self.assertEqual('hands', f.road_move['phase'])
            let_go(f)
            for p in f.players:
                p['pos'] = center(20, 30)
            run(f, 8)
            self.assertIn('卡比兽', str(f.notices[0]))
            self.assertEqual('hands', f.road_move['phase'])
            f.notices = [None, None]
            self.assertTrue(run(f, 90, f.road_ready))
            for i in (0, 1):  # nobody saw it leave, so they are told
                self.assertEqual(LEFT_ALONE, f.notices[i][1], way)
            # Whoever comes back in time still sees it.
            f = game()
            wake(f, way)
            let_go(f)
            before = [p['pos'] for p in f.players]
            for p in f.players:
                p['pos'] = center(20, 30)
            run(f, 40)
            for p, pos in zip(f.players, before):
                p['pos'] = pos
            self.assertTrue(run(f, 40, lambda: f.road_move['phase'] == 'show'))
            f.notices = [None, None]
            run(f, 60, f.road_ready)
            self.assertNotIn(LEFT_ALONE, str(f.notices))

    def test_it_only_says_it_waited_when_it_did(self):
        for way in ('bread', 'flute'):
            for stay, text in ((0, LEFT_AT_ONCE), (3, LEFT_AT_ONCE), (10, LEFT_ALONE)):
                f = game()
                wake(f, way)
                self.assertEqual('hands', f.road_move['phase'])
                if stay:  # first out of sight in the meadow, then to another map
                    let_go(f)
                    for p in f.players:
                        p['pos'] = center(20, 30)
                    run(f, stay)
                    self.assertEqual('hands', f.road_move['phase'])
                f.notices = [None, None]
                for p in f.players:
                    p.update(region=RANCH, pos=center(7, 24))
                self.assertTrue(run(f, 1, f.road_ready), (way, stay))
                for i in (0, 1):
                    self.assertEqual(text, f.notices[i][1], (way, stay))

    def test_small_talk_is_silent_while_the_story_speaks(self):
        f = game()
        f.players[0]['pos'], f.players[1]['pos'] = center(33, 20), center(34, 20)
        run(f, 5)
        f.banter, f.banter_next = [(1, '这里的风好大！')], f.now
        run(f, .2)
        self.assertTrue(f.speech[1])
        f.road_solve(0, 'flute', 'help')
        for _ in range(80):
            run(f, .1)
            if any(row[0] in ('A', 'B') for row in f.mead_says):
                self.assertFalse(any(f.speech))

    def test_its_paw_is_reached_from_every_side_in_every_nap(self):
        for way in (None, *NAPS):
            f = game()
            f.flags['meadow_met'] = '1'
            if way:
                f.flags.update(road='1', road_method=way, mead_flour='0')
            place, walls = f.paw_place(), f.walls(0, MEADOW)
            self.assertTrue(clear(place, MEADOW, walls), way)
            for dx, dy in ((-20, 6), (15, 6), (0, 14), (0, 0)):
                f.players[0]['pos'] = [place[0]+dx, place[1]+dy]
                self.assertTrue(clear(f.players[0]['pos'], MEADOW, walls), (way, dx, dy))
                self.assertEqual('mead_paw', f.road_actions(0, MEADOW)[0]['id'])
                f.act(0, 'site', 'mead_paw')
                self.assertTrue(run(f, 2, lambda: f.mead_paw['at']), (way, dx, dy))
                self.assertEqual(2 if way else 4, f.players[0]['face'])
                run(f, 3)

    def test_all_along_its_cheek_one_says_hello(self):
        for way in NAPS:
            f = game()
            f.flags.update(road='1', road_method=way, mead_flour='0')
            (x, y), walls = f.paw_place(), f.walls(0, MEADOW)
            for dx in (-60, -40, -20):
                f.players[0]['pos'] = [x+dx, y+8]
                if clear(f.players[0]['pos'], MEADOW, walls):
                    spot = f.road_actions(0, MEADOW)[0]
                    self.assertEqual('mead_paw', spot['id'], (way, dx))
                    self.assertLessEqual(dist(f.players[0]['pos'], (x, y)), spot['reach'])
            f.players[0]['pos'] = [x, y+40]
            self.assertNotIn('mead_paw', ids(f, 0), way)  # further down the other things have their turn

    def test_it_does_not_sit_up_in_the_middle_of_a_hello(self):
        for way, (first, last) in AWAKE.items():
            f = game()
            f.flags.update(road='1', road_method=way, mead_flour='0')
            clock(f, first-.03)
            f.players[0]['pos'] = f.paw_place()
            f.act(0, 'site', 'mead_paw')
            self.assertTrue(run(f, 1, lambda: f.mead_paw['at']))
            clock(f, first+.01)
            at = f.now
            self.assertTrue(run(f, HELLO+1, f.road_awake), way)
            self.assertGreaterEqual(f.now-at, HELLO-.6)

    def test_xiaosui_steps_out_from_below_a_face_once_and_stays(self):
        """The bubble over her head would lie on it, and nobody walks off in the middle of a talk."""
        def below(girl, p):
            return abs(girl.pos[0]-p['pos'][0]) < 24 and 0 < girl.pos[1]-p['pos'][1] < 72
        cases = [((x, 24), at) for x in (49, 50, 51, 52)
                 for at in ((0, -24), (0, -30), (0, -38), (0, -43), (24, -14), (-20, -30))]
        cases.append(((52, 23), (24, -14)))
        for solo in (True, False):
            for (x, y), (dx, dy) in cases:
                f = game(solo)
                girl = f.life.residents[WAITS_AT]
                girl.z, girl.pos = MEADOW, center(x, y)
                girl.waypoints.clear()
                u, v = girl.pos
                f.players[0]['pos'], f.players[1]['pos'] = [u+dx, v+dy], center(x-3, y-1)
                f.life.speak(f, 0, WAITS_AT, False)
                run(f, 2.5)
                rest = list(girl.pos)
                with self.subTest(solo=solo, girl=(x, y), trainer=(dx, dy)):
                    self.assertEqual('meadow_mill', f.panel[0][0])
                    self.assertFalse(below(girl, f.players[0]), (rest, f.players[0]['pos']))
                    self.assertLess(dist(rest, f.players[0]['pos']), 72)
                    for _ in range(80):
                        f.tick(.1)
                        self.assertEqual(rest, girl.pos)
                    self.assertFalse(girl.moving)

    def test_xiaosui_stays_when_the_friend_starts_to_talk_too(self):
        f = game(False)
        girl = f.life.residents[WAITS_AT]
        girl.z, girl.pos = MEADOW, center(50, 24)
        girl.waypoints.clear()
        u, v = girl.pos
        f.players[0]['pos'], f.players[1]['pos'] = [u, v-38], center(47, 23)
        f.life.speak(f, 0, WAITS_AT, False)
        run(f, 2.5)
        rest = list(girl.pos)
        self.assertNotEqual([u, v], rest)
        f.players[1]['pos'] = [rest[0], rest[1]-30]
        f.life.speak(f, 1, WAITS_AT, False)
        self.assertEqual('meadow_mill', f.panel[1][0])
        run(f, 1)
        f.panel[0] = None  # the first one has read it
        run(f, 2)
        self.assertEqual(rest, girl.pos)
        f.panel[1] = None
        f.players[0]['pos'], f.players[1]['pos'] = center(47, 23), center(46, 23)
        run(f, 4)  # the usual pause after a talk is about three seconds
        self.assertNotEqual(rest, girl.pos)  # and paces again afterwards

    def test_it_answers_a_hello(self):
        for woken in (False, True):
            f = game()
            f.flags['meadow_met'] = '1'
            if woken:
                f.flags.update(road='1', road_method='bread', mead_flour='0')
            place = f.paw_place()
            f.players[0]['pos'] = [place[0]-10, place[1]+4]
            self.assertTrue(clear(f.players[0]['pos'], MEADOW, f.walls(0, MEADOW)))
            self.assertIn('mead_paw', ids(f, 0))
            said = set()
            for _ in range(3):
                f.act(0, 'site', 'mead_paw')
                f.act(0, 'site', 'mead_paw')  # twice at once is once
                self.assertTrue(run(f, 2, lambda: f.mead_paw['at']))
                self.assertLess(dist(place, f.players[0]['pos']), 1)
                self.assertEqual(['mead_paw'], [s['id'] for s in f.road_actions(0, MEADOW) if s.get('first')])
                said.add(f.mead_says[-1][2])
                self.assertTrue(run(f, 3, lambda: not f.mead_paw))
                self.assertIn('mead_paw', ids(f, 0))  # never a battle under the same key
            self.assertEqual(3, len(said))
            self.assertEqual(woken, 'road' in f.flags)


def lead(f, form, seat=0):
    f.players[seat]['lead'] = form
    f.books[seat][f.players[seat]['slot']]['form'] = form


class Arrivals(unittest.TestCase):
    """Whoever comes stands in the dark until the ground is painted. Scenes wait and start for them from
    their beginning, but not for longer than eight seconds and never while somebody watches."""

    def setUp(self):
        self.f = game()

    def come(self, *seats):
        for i in seats:
            self.f.arrival(i)

    def see(self, *seats):
        for i in seats:
            self.f.act(i, 'here', ['seen', self.f.players[i]['region']])

    def waking(self):
        self.f.start_road_move('bread', (0, 1), 'show')
        self.f.road_show()
        return self.f.road_move

    def age(self, start):
        return self.f.now-start

    def cart(self):
        f = self.f
        f.flags.update({'road': '1', 'road_method': 'bread', 'mead_due': '1'})
        clock(f, 10)
        girl = f.life.residents[WAITS_AT]
        girl.z, girl.pos = MEADOW, center(50, 24)
        girl.waypoints.clear()

    def test_the_cart_leaves_when_it_is_seen(self):
        for seats in ((0, 1), (1,)):
            self.setUp()
            self.cart()
            self.come(*seats)
            run(self.f, 4)
            self.assertIsNone(self.f.mead_cart)
            self.assertEqual([], [r for r in self.f.mead_says if r[0] == 'xiaosui'])
            self.see(*seats)
            self.assertTrue(run(self.f, 9, lambda: self.f.mead_cart))  # once she is back beside it
            self.assertLessEqual(self.age(self.f.mead_cart), 0)

    def test_a_page_that_never_reports_is_not_waited_for(self):
        self.cart()
        self.come(0, 1)
        self.assertFalse(run(self.f, 7.8, lambda: self.f.mead_cart))
        self.assertTrue(run(self.f, 9, lambda: self.f.mead_cart))
        # A report from the place before counts for nothing.
        self.come(0)
        self.f.act(0, 'here', ['seen', RANCH])
        self.f.act(0, 'here', None)
        self.assertEqual([0], self.f.mead_dark())

    def test_a_scene_nobody_sees_starts_again(self):
        move = self.waking()
        run(self.f, 5)
        self.come(0, 1)
        run(self.f, 5)
        self.assertLess(self.age(move['at']), .2)
        sound = next(q for q in self.f.mead_fx if q[1] == 'show')
        self.assertGreater(sound[2], self.f.now)  # not yet
        self.see(0, 1)
        run(self.f, 3)
        self.assertAlmostEqual(3, self.age(move['at']), delta=.3)
        self.assertAlmostEqual(3, self.age(sound[2]), delta=.4)
        # And on its way out of the lane, until that is free.
        run(self.f, 8, lambda: self.f.mead_walk)
        run(self.f, .7)
        self.assertTrue(self.f.road_move)
        self.come(0, 1)
        run(self.f, .2)
        self.assertLess(self.age(self.f.mead_walk['at']), .2)

    def test_a_report_before_the_next_step_counts(self):
        f = self.f
        run(f, .3)
        for i in (0, 1):
            f.players[i].update(region=RANCH, pos=center(20, 24))
            self.see(i)
        run(f, .3)
        self.assertEqual([0, 0], f.unseen)
        f.players[0].update(region=MEADOW, pos=center(59, 24))
        f.act(0, 'here', ['seen', RANCH])  # still about the place before
        run(f, .1)
        self.assertEqual([0], f.mead_dark())

    def test_a_free_lane_stays_free(self):
        """With the bread the lane opens while Snorlax still walks: it does not start in it again."""
        f = self.f
        f.flags['mead_due'] = '1'
        clock(f, 10)
        self.waking()
        self.assertTrue(run(f, 40, lambda: f.mead_walk and not f.road_move))
        since = f.mead_walk['at']
        self.come(0, 1)
        run(f, 1)
        self.assertTrue(f.mead_walk is None or f.mead_walk['at'] == since)

    def test_a_scene_somebody_watches_goes_on(self):
        move = self.waking()
        run(self.f, 3)
        self.come(1)
        run(self.f, 2)
        self.assertAlmostEqual(5, self.age(move['at']), delta=.3)

    def test_the_song_and_its_sleep_start_again_together(self):
        f = self.f
        f.mead_song, f.mead_later = f.now, [(f.now+3.2, 0), (f.now+4.3, 1), (f.now+6.8, 'pig')]
        f.mead_effect('song', 0)
        gaps = [t-f.mead_song for t, _ in f.mead_later]
        run(f, 1.5)
        self.come(0, 1)
        run(f, 4)
        self.assertLess(self.age(f.mead_song), .2)
        self.assertEqual([round(q, 1) for q in gaps], [round(t-f.mead_song, 1) for t, _ in f.mead_later])
        self.see(0, 1)
        run(f, 1)
        self.assertEqual(1, sum(q[1] == 'song' and q[2] <= f.now for q in f.mead_fx))


class FriendFarAway(unittest.TestCase):
    """Both read a talk wherever they are on the meadow. Whoever is not there does not speak as if."""

    def setUp(self):
        self.f = game()
        for p in self.f.players:
            p['pos'] = center(53, 24)

    def away(self, seat, at=(12, 30)):
        self.f.players[seat]['pos'] = center(*at)
        self.f.tick(.05)
        self.f.unseen = [0, 0]

    def speakers(self, i):
        return [row['speaker'] for row in self.f.actions(i)['dialogue']]

    def test_only_who_stands_at_snorlax_talks_about_it(self):
        for seat, name, other in ((0, '甲', '乙'), (1, '乙', '甲')):
            self.setUp()
            f = self.f
            self.away(1-seat)
            f.inspect(seat, 'road')
            run(f, .3)
            self.assertEqual(f.panel[0], f.panel[1])  # the friend still reads along
            rows = f.actions(seat)['dialogue']
            shout = next(n for n, r in enumerate(rows) if r['speaker'] == other)
            self.assertTrue(rows[shout]['text'].startswith('喂——'))
            self.assertEqual(1, self.speakers(seat).count(other))
            self.assertIn(name, self.speakers(seat))
            f.act(seat, 'heard', f.panel[seat][1])
            for _ in range(3):
                f.panel = [None, None]
                f.listen = [None, None]
                f.inspect(seat, 'road')
                self.assertNotIn(other, self.speakers(seat))

    def test_beside_each_other_both_talk(self):
        self.f.inspect(0, 'road')
        self.assertLessEqual({'甲', '乙'}, set(self.speakers(0)))

    def test_the_people_of_the_meadow_are_answered_by_who_stands_there(self):
        for key, seat, name in ((PU, 1, '乙'), (DUO, 0, '甲'), (MAILI, 0, '甲')):
            self.setUp()
            self.away(1-seat, (32, 41))
            said = {who for who, _ in self.f.folk_rows(seat, key, 'meet')}
            self.assertNotIn('AB'[1-seat], said)
            self.assertIn('AB'[seat], said, (key, name))

    def test_nobody_reports_what_they_have_not_seen(self):
        for way in ('fight', 'bread', 'flute'):
            self.setUp()
            f = self.f
            self.away(1)
            wake(f, way)
            run(f, 60, f.road_ready)
            self.assertTrue(told(f))
            self.assertEqual({'甲'}, set(self.speakers(0)), way)
        self.assertIn('乙', f.actions(0)['text'])  # who has to be shown how it danced

    def test_the_second_bread_is_read_once_and_no_note_tells_who_gave_it(self):
        for bags in ((2, 0), (0, 2), (1, 1)):
            for giver in (0, 1):
                self.setUp()
                f = self.f
                f.flags.update(road='1', road_method='bread', mead_flour='-1', meadow_met='1')
                for i in (0, 1):
                    f.life.bags[i]['bread'] = bags[i]
                    x, y = NAPS['bread']
                    f.players[i]['pos'] = center(x-2, y+1)
                f.inspect(1, 'road')
                run(f, .3)
                self.assertEqual(f.panel[0], f.panel[1])
                f.act(giver, 'resolve', [f.panel[giver][1], 'mead_snack'])
                run(f, 1)  # whoever has to step to the side first reads it a moment later
                stories = [[title for title, _ in f.words[i]] for i in (0, 1)]
                self.assertEqual(['卡比兽', '卡比兽'], [row[0] for row in stories])  # both at the same time
                self.assertTrue(f.reads_along(0))
                payer = giver if bags[giver] else 1-giver
                self.assertEqual([1, 1], [len(rows) for rows in stories])
                self.assertEqual(payer != giver, '好友用了' in str(f.notices[payer]))
                self.assertEqual(bags[payer]-1, f.life.bags[payer]['bread'])


class Lullaby(unittest.TestCase):
    def sung(self, solo, form):
        f = game(solo)
        run(f, 9)  # the news of the first partner is over
        self.assertTrue(f.road_xiaosui_here())
        for i in (0, 1):
            f.players[i].update(pos=center(52, 23+i))
        lead(f, form)
        self.assertNotIn('mead_push', ids(f, 0))  # it would hide the button to sing
        f.act(0, 'site', 'road')
        self.assertTrue(run(f, 3, lambda: f.egg_scene))
        return f

    def test_everybody_sleeps_except_snorlax(self):
        for solo, form, hair in ((False, 'jigglypuff', 'moustache'), (True, 'igglybuff', 'whiskers'),
                                 (True, 'wigglytuff', 'curls')):
            with self.subTest(form=form, solo=solo):
                f = self.sung(solo, form)
                self.assertTrue(run(f, 25, lambda: all(f.dozing(w) for w in (0, 1, 'xiaosui'))))
                f.act(0, 'move', center(40, 25))
                self.assertFalse(f.paths[0])
                self.assertTrue(f.busy(0))  # nothing attacks and no button to fight
                self.assertTrue(run(f, 25, lambda: 'road' in f.flags))
                self.assertEqual('lullaby', f.road_way())
                self.assertEqual('sleep', f.egg_scene['cast']['xiaosui']['pose'])  # only Snorlax is awake
                self.assertTrue(f.dozing(0) and f.dozing(1))
                self.assertEqual(hair, f.hair())
                self.assertTrue(run(f, 40, f.road_ready))
                self.assertTrue(told(f))
                self.assertIn('谁画的', str(f.actions(0)['text']))
                f.panel = [None, None]
                self.assertTrue(run(f, 90, lambda: f.mead_walk is None and FLOUR in f.flags))
                self.assertTrue(f.egg_seen('lullaby'))
                run(f, 1)
                self.assertFalse(f.dozing(0) or f.held(0) or f.held(1))
                clock(f, 5)
                self.assertEqual(hair, f.hair())
                clock(f, 7)
                self.assertEqual('', f.hair())

    def test_xiaosui_yawns_where_she_stands(self):
        f = game()
        girl = f.life.residents[WAITS_AT]
        self.assertFalse(run(f, 5, lambda: f.egg_murmur))  # she is still at the mill
        f.tide_story['active'] = True
        self.assertTrue(run(f, 60, lambda: f.egg_murmur))
        said = f.view(0)['trip']['eggs']['murmur']
        self.assertEqual([*girl.pos, '哈——欠——。谁要是会唱歌就好了，我都两天没睡了。', 'lullaby'], said)
        run(f, 2)
        self.assertEqual(said, f.view(0)['trip']['eggs']['murmur'])  # she does not walk off meanwhile
        self.assertTrue(run(f, 10, lambda: not f.egg_murmur and girl.moving))

    def test_leaving_before_the_end_wakes_everybody(self):
        f = self.sung(False, 'jigglypuff')
        run(f, 25, lambda: bool(f.dozing(0)))
        f.egg_end()
        self.assertTrue(run(f, 20, lambda: not (f.dozing(0) or f.dozing(1))))
        self.assertNotIn('road', f.flags)
        run(f, 1)
        self.assertEqual(MEADOW, f.life.residents[5].z)

    def test_singing_again_beside_the_napping_snorlax(self):
        f = game()
        f.flags.update(road='1', road_method='lullaby', mead_flour='0')
        x, y = NAPS['lullaby']
        for i in (0, 1):
            f.players[i].update(pos=center(x-2+i, y+1))
        self.assertNotIn('mead_sing', ids(f, 0))
        lead(f, 'jigglypuff')
        run(f, .3)
        f.unseen = [0, 0]  # they were moved here, and see it
        f.act(0, 'site', 'mead_sing')
        self.assertTrue(run(f, 9, lambda: bool(f.hair())))
        self.assertTrue(run(f, 6, lambda: not f.dozing(0)))

    def test_an_igglybuff_comes_to_the_tulips(self):
        f = game()
        self.assertTrue(any(m['key'] == 'igglybuff' for m in f.local[MEADOW].values()))


class Folk(unittest.TestCase):
    def test_everybody_reaches_every_post_of_the_day(self):
        for key, day in DAYS.items():
            for _, post, _ in day:
                self.assertTrue(clear(center(*post), MEADOW), (key, post))
        f = game()
        for hour in range(24):
            f.now += 20
            run(f, 12)
            for key in DAYS:
                self.assertTrue(clear(f.folk_of(key)['pos'], MEADOW), (key, f.life.hour(f.now)))

    def test_talks_differ_by_what_they_do_and_end_with_something_to_do(self):
        f = game()
        spot = next(s for s in f.locations(MEADOW) if s['id'] == PU)
        f.players[0].update(pos=center(spot['x'], spot['y']+1))
        f.act(0, 'site', PU)
        f.tick(.05)
        first = f.actions(0)
        self.assertIn('东南风', str(first['text']))
        self.assertEqual(['together', 'bye'], [k for k, _ in first['buttons']])
        read_all(f)
        f.act(0, 'resolve', [f.panel[0][1], 'together'])
        self.assertIn('mead_did:wind', f.flags)

    def test_the_boy_sleeps_in_the_mill(self):
        f = game()
        for hour, home in ((10, False), (21.2, True), (2, True)):
            clock(f, hour)
            run(f, 25)
            self.assertEqual(home, f.folk_visible(MAILI_BED), hour)
            self.assertEqual(not home, f.folk_visible(MAILI), hour)

    def test_xiaoshu_has_a_day_of_his_own(self):
        f, at = game(), {}
        for p in f.players:
            p['region'] = RANCH  # with nobody on the meadow he is simply there
        for hour in (9, 12.5, 16, 19.5, 23):
            clock(f, hour)
            run(f, .2)
            inside = f.folk_visible(SHU_MILL)
            self.assertNotEqual(inside, f.folk_visible(SHU), hour)
            key = SHU_MILL if inside else SHU
            at[hour] = 'mill' if inside else tuple(f.folk_of(SHU)['goal'])
            spot = f.folk_point(dict(id=key))
            self.assertEqual((6, ''), (spot['trainer'], spot['outfit']))
            self.assertEqual('对话', SPOTS[key].get('verb') or places.VERBS.get(key))
            f.ticket += 1
            f.panel[0] = (key, f.ticket)
            rows = f.actions(0)['dialogue']
            self.assertIn('小树', [r['speaker'] for r in rows], hour)
            self.assertNotIn('旁白', [r['speaker'] for r in rows], hour)
            f.panel[0] = None
        self.assertEqual(['mill', 'mill'], [at[12.5], at[23]])
        self.assertEqual(4, len(set(at.values())))

    def test_nobody_leaves_the_mill_in_the_middle_of_a_word(self):
        f = game()
        s = SPOTS[SHU_MILL]
        for p in f.players:
            p.update(region=s['z'], pos=center(s['x']+1, s['y']))
        clock(f, 13)
        run(f, .2)
        f.panel[0] = (SHU_MILL, f.ticket)
        clock(f, 14.2)
        run(f, 2)
        self.assertTrue(f.folk_visible(SHU_MILL))
        f.panel[0] = None
        run(f, 1)
        self.assertTrue(f.folk_visible(SHU))

    def test_no_two_people_share_a_line(self):
        lines = [line for who in (PU, DUO, MAILI, SHU) for v in LINES[who].values()
                 for line in v]
        self.assertEqual(len(lines), len(set(lines)))

    def test_cart_stands_free_of_doors(self):
        x, y = beside_gate()
        self.assertTrue(all(clear(center(x+d, y), RANCH) for d in (-1, 0, 1)))
        self.assertTrue(clear(center(x+1, y+1), RANCH))
        self.assertTrue(all(clear(center(*q), MEADOW) for q in CART_CELLS))
        self.assertLess(dist((x, y), (SPOTS['mead_cart']['x'], SPOTS['mead_cart']['y'])), 2)
        self.assertEqual((x, y), cell(center(x, y)))


if __name__ == '__main__':
    unittest.main()
