"""Windmill Meadow when things do not go as planned: a friend who is elsewhere, fighting, riding or
reading, a scene that ends at night, a restart in the middle, and words that must fit the picture."""
import itertools
import json
import re
import subprocess
import unittest
from math import dist
from pathlib import Path
from unittest import mock

from activities.map_play import SPOTS
from reading import read_all
from rooms.saves import REMODELED_REGIONS
from stories import meadow_folk
from stories.meadow_data import BACK, BODY, CART_CELLS, ENTRANCE, FLUTE_PUSHED, MEADOW, MILL, NAPS, RANCH, SIDE, SLEEPING, XIAOSUI
from stories.meadow_flour import FLOUR
from stories.meadow_folk import BEHIND_OAK, DAYS, DUO, MAILI, MAILI_BED, NAMES, PU, SHU, SHU_MILL
from test_meadow_story import clock, game, ids, lead, run, told, wake
from world.regions import MAPS, Z, cell, center, clear
from world.sky import RAIN

WEB = Path(__file__).parents[1]/'web'

TIDE = Z('tide_town')


def restart(f):
    """What a server restart leaves: flags and the clock, but no scene."""
    f.init_road()
    f.init_eggs()
    f.panel = [None, None]
    f.load_meadow()


def met(f, *keys):
    """Both have met these people already."""
    for seen in f.seen:
        seen.update({'told:mead_meet:'+key: '1' for key in keys or DAYS})


def alone(f):
    """The friend is too far away to listen: one who has not heard a talk makes it long again."""
    return mock.patch.object(f, 'can_listen', lambda *who: False)


def talk(f, i, key):
    """The words of a new talk with this person, read alone to the last page."""
    f.panel[i] = None
    f.ticket += 1
    f.panel[i] = (key, f.ticket)
    with alone(f):
        text = str(f.actions(i)['text'])
    f.act(i, 'heard', f.ticket)
    f.panel[i] = None
    f.count_heard()
    return text


def girl(f, i=0):
    f.panel[i] = None
    f.tide_talk(i, 5)
    with alone(f):
        text = str(f.actions(i)['text'])
    f.act(i, 'heard', f.panel[i][1])
    f.panel[i] = None
    f.count_heard()
    return text


class SongWithoutTheFriend(unittest.TestCase):
    def begin(self, friend, solo=False):
        f = game(solo)
        run(f, 9)
        f.players[0].update(pos=center(52, 23))
        friend(f)
        lead(f, 'jigglypuff')
        f.act(0, 'site', 'road')
        self.assertTrue(run(f, 3, lambda: f.egg_scene))
        return f

    def to_the_end(self, f):
        """The whole song. Returns everything written on the screen."""
        said = set()
        for _ in range(900):
            f.tick(.1)
            said |= {str(w['text']) for w in (f.egg_scene or {}).get('says', ()) if w.get('text')}
            self.assertFalse(f.dozing(1), f.now)
            if f.road_ready():
                break
        self.assertTrue(f.road_ready())
        return said

    def check(self, friend):
        f = self.begin(friend)
        said = self.to_the_end(f)
        self.assertIn('甲睡着了。', said)
        self.assertNotIn('乙也睡着了。', said)
        worn = f.road_view(0, MEADOW)['mead']['worn']
        self.assertEqual(['moustache', None], [w or None for w in worn])
        return f

    def test_a_friend_on_another_map_goes_on_playing(self):
        f = self.check(lambda f: f.players[1].update(region=TIDE, pos=center(30, 30)))
        self.assertEqual(TIDE, f.players[1]['region'])
        self.assertIsNone(f.panel[1])
        self.assertTrue(told(f))
        self.assertNotIn('你也有。」\n乙', str(f.actions(0)['text']))  # nobody answers from far away
        self.assertNotIn('乙：', str(f.actions(0)['text']))

    def test_a_friend_at_the_far_end_stays_awake(self):
        self.check(lambda f: f.players[1].update(pos=center(12, 8)))

    def test_a_friend_in_a_battle_keeps_every_input(self):
        # Out of hearing: beside the singer nobody can begin a battle (WhileSomebodySings).
        f = self.begin(lambda f: f.players[1].update(pos=center(38, 24)))
        m = next(iter(f.local[MEADOW].values()))
        m['pos'] = center(38, 24)
        f.act(1, 'challenge', m['id'])
        battle, at, heard = f.fights[1], list(f.players[1]['pos']), []
        self.assertTrue(battle)
        act, battle.act = battle.act, lambda *a: heard.append(a)
        for n in range(150):
            f.act(1, 'attack', 1)
            f.tick(.1)
        self.assertIs(battle, f.fights[1])
        self.assertEqual(150, len(heard))
        self.assertEqual(at, f.players[1]['pos'])
        self.assertFalse(f.dozing(1))

    def test_a_friend_who_reads_keeps_the_page(self):
        f = self.begin(lambda f: f.players[1].update(pos=center(48, 26)))
        f.tell(1, (('旁白', '一页。'),), both=False)
        f.tick(.05)
        page = f.panel[1]
        self.assertTrue(page)
        run(f, 14)
        self.assertEqual(page, f.panel[1])
        self.assertFalse(f.dozing(1))

    def test_a_friend_who_walked_away_is_left_alone(self):
        f = self.begin(lambda f: f.players[1].update(pos=center(52, 24)))
        run(f, 1)
        f.players[1].update(pos=center(34, 30))
        f.paths[1].clear()
        self.to_the_end(f)

    def test_nobody_offers_to_push_during_the_song(self):
        f = self.begin(lambda f: f.players[1].update(pos=center(53, 24)))
        for _ in range(100):
            f.tick(.1)
            self.assertNotIn('mead_push', ids(f, 1))

    def test_a_song_that_is_cut_short_wakes_the_sleepers_at_once(self):
        f = self.begin(lambda f: f.players[1].update(pos=center(52, 24)))
        self.assertTrue(run(f, 25, lambda: f.dozing(1)))
        f.egg_end()
        self.assertTrue(run(f, 3, lambda: not (f.dozing(0) or f.dozing(1) or f.dozing('xiaosui'))))

    def test_again_beside_the_napping_snorlax_only_the_listeners_are_drawn_on(self):
        f = game()
        f.flags.update(road='1', road_method='fight', mead_flour='0')
        x, y = NAPS['fight']
        f.players[0].update(pos=center(x-2, y+1))
        f.players[1].update(region=TIDE, pos=center(30, 30))
        lead(f, 'jigglypuff')
        f.act(0, 'site', 'mead_sing')
        said = set()
        for _ in range(140):
            f.tick(.1)
            said |= {row[0] for row in f.mead_says}
        self.assertEqual({'A'}, said & {'A', 'B'})
        self.assertFalse(f.road_view(1, TIDE).get('mead', {}).get('worn', [0, 0])[1])


class Push(unittest.TestCase):
    def test_together_only_from_beside_the_lane(self):
        for at in ((53, 14), (53, 33), (53, 40), (55, 36), (51, 43)):
            f = game()
            f.players[0].update(pos=center(53, 23))
            f.players[1].update(pos=center(*at))
            f.act(0, 'site', 'mead_push')
            self.assertNotIn('mead_push', ids(f, 1), at)
            f.act(1, 'site', 'mead_push')
            f.tick(.05)
            self.assertLess(dist(f.players[1]['pos'], center(*at)), 5, at)

    def test_everybody_beside_the_lane_walks_there(self):
        near = [(x, y) for x in range(47, 58) for y in range(17, 31)
                if clear(center(x, y), MEADOW, set(BODY+CART_CELLS)) and dist((x, y), SIDE) < 6 and x > 48]
        self.assertGreater(len(near), 20)
        for at in near:
            f = game()
            f.players[0].update(pos=center(53, 23))
            f.players[1].update(pos=center(*at))
            f.act(0, 'site', 'mead_push')
            run(f, .5)
            self.assertIn('mead_push', ids(f, 1), at)
            far, a = 0, list(f.players[1]['pos'])
            f.act(1, 'site', 'mead_push')
            for _ in range(200):
                f.tick(.05)
                far, a = max(far, dist(a, f.players[1]['pos'])), list(f.players[1]['pos'])
                if f.mead_react:
                    break
            self.assertLess(far, 12, at)
            self.assertEqual('roll', f.mead_react['kind'], at)

    def test_the_answer_being_given_is_not_thrown_away(self):
        f = game()
        f.flags['meadow_met'] = '1'
        f.players[0].update(pos=center(53, 24))
        f.players[1].update(pos=center(40, 25))
        f.act(0, 'site', 'road')
        run(f, .3)
        read_all(f)
        f.listen, f.panel[1] = [None, None], None
        f.players[1].update(pos=center(53, 23))
        f.act(1, 'site', 'mead_push')
        run(f, .5)
        self.assertTrue(f.mead_shove[1])
        f.act(0, 'resolve', [f.panel[0][1], 'fight'])
        self.assertTrue(f.fights[0])
        run(f, 3)
        self.assertIsNone(f.mead_react)  # nobody rolls it over in the middle of a battle
        self.assertFalse(f.held(1))

    def test_bread_during_a_push(self):
        f = game()
        f.players[1].update(pos=center(53, 23))
        f.act(1, 'site', 'mead_push')
        wake(f, 'bread')
        f.tick(.05)
        self.assertFalse(any(f.mead_shove) or f.players[1]['moving'])

    def test_not_while_the_friend_fights_it(self):
        f = game()
        f.begin_trial(1, 'road', False)
        f.players[0].update(pos=center(53, 23))
        self.assertNotIn('mead_push', ids(f, 0))
        f.act(0, 'site', 'mead_push')
        run(f, 3)
        self.assertIsNone(f.mead_react)


class NightAndRestart(unittest.TestCase):
    def test_a_lane_opened_late_lets_the_flour_go_in_the_morning(self):
        for hour in (17.2, 17.9, 20, 2):
            with self.subTest(hour=hour):
                f = game()
                clock(f, hour)
                f.tick(.05)
                wake(f, 'flute')
                self.assertTrue(run(f, 60, f.road_ready))
                f.panel = [None, None]
                run(f, 20)
                self.assertNotIn(FLOUR, f.flags)
                self.assertIn('cart', f.road_view(0, MEADOW)['mead'])
                self.assertTrue(set(CART_CELLS) <= set(f.road_walls(MEADOW)))
                self.assertNotIn('面粉车', ''.join(map(str, f.log[0])))
                self.assertRegex(girl(f), '天一亮|明早')
                clock(f, 6)
                self.assertTrue(run(f, 60, lambda: f.mead_cart is not None))
                self.assertNotIn('脸', str(f.mead_says))
                self.assertTrue(run(f, 20, lambda: FLOUR in f.flags))
                run(f, .5)
                self.assertTrue(f.cart_today())
                self.assertEqual(RANCH, f.life.residents[5].z)
                self.assertIn('到了', girl(f))
                self.assertIn('面粉车', ''.join(map(str, f.log[0])))

    def test_nobody_on_the_meadow_in_the_morning(self):
        f = game()
        clock(f, 21)
        wake(f, 'bread')
        run(f, 60, f.road_ready)
        for p in f.players:
            p.update(region=TIDE, pos=center(30, 30))
        clock(f, 8)
        run(f, 2)
        self.assertTrue(f.cart_today())

    def test_the_cart_never_appears_or_goes_before_somebodys_eyes(self):
        f = game()
        clock(f, 21)
        wake(f, 'bread')
        run(f, 60, f.road_ready)
        for p in f.players:
            p.update(region=RANCH, pos=center(9, 25))
        f.panel = [None, None]
        clock(f, 8)
        run(f, 2)
        self.assertFalse(f.cart_today())
        for p in f.players:
            p['pos'] = center(35, 25)
        run(f, 2)
        self.assertTrue(f.cart_today())
        f.players[0]['pos'] = center(9, 25)
        run(f, 1)
        clock(f, 19)
        run(f, 1)
        self.assertTrue(f.cart_today())  # still being looked at
        f.players[0]['pos'] = center(35, 25)
        run(f, 1)
        self.assertFalse(f.cart_today())

    def test_a_restart_in_the_middle_still_delivers_the_flour(self):
        for way in ('bread', 'flute', 'fight'):
            with self.subTest(way=way):
                f = game()
                wake(f, way)
                run(f, 3)
                restart(f)
                self.assertTrue(run(f, 90, lambda: FLOUR in f.flags))
                run(f, .5)
                self.assertTrue(f.cart_today())
                self.assertEqual(RANCH, f.life.residents[5].z)

    def test_an_old_save_does_not_get_a_second_delivery(self):
        f = game()
        f.flags.update(road='卡比兽走到路边睡着了。', road_method='bread')
        restart(f)
        run(f, 5)
        self.assertIsNone(f.mead_cart)
        self.assertFalse(f.cart_today())
        self.assertNotIn('cart', f.road_view(0, MEADOW)['mead'])

    def test_the_lane_opens_as_soon_as_it_is_empty(self):
        for way in ('fight', 'bread', 'flute', 'lullaby'):
            f = game()
            f.flags.update(road='1', road_method=way)
            f.start_road_move(way, [0], 'show')
            out = None
            self.assertTrue(run(f, 12, lambda: f.mead_walk))
            for _ in range(200):
                f.tick(.05)
                x, y = (f.mead_walk_point() or [center(*NAPS[way])])[0]
                gone = x < center(ENTRANCE, 0)[0]-12 or abs(y-center(0, 24)[1]) > 48
                out = out or gone and f.now
                if f.road_ready():
                    break
            self.assertTrue(f.road_ready() and out, way)  # neither too early nor too late
            self.assertLess(f.now-out, .6, way)

    def test_wild_partners_of_old_saves_are_moved_to_free_ground(self):
        self.assertIn(MEADOW, REMODELED_REGIONS)


class Roles(unittest.TestCase):
    def test_the_friend_takes_over_when_the_holder_leaves(self):
        for way, verb in (('bread', '递近一点'), ('flute', '吹一声')):
            f = game()
            wake(f, way)
            f.players[0].update(region=TIDE, pos=center(30, 30))
            f.tick(.05)
            hand = next(s for s in f.road_actions(1, MEADOW) if s['id'] == 'mead_hand')
            self.assertEqual(verb, hand['verb'])
            move = f.road_view(1, MEADOW)['mead']['move']
            self.assertEqual((1, False), (move['lead'], move['both']))

    def test_everybody_walks_to_the_front_row(self):
        for at in ((47, 24), (52, 29), (49, 28)):
            f = game()
            f.players[0].update(pos=center(52, 24))
            f.players[1].update(pos=center(*at))
            wake(f, 'flute')
            most = 0
            for _ in range(500):
                a = list(f.players[1]['pos'])
                f.tick(.05)
                most = max(most, dist(a, f.players[1]['pos']))
                if f.road_move and f.road_move['phase'] == 'leave':
                    break
            self.assertLess(most, 12, at)
            self.assertLess(dist(f.players[1]['pos'], center(*BACK[1])), 3)


def riding(f, i, at=(50, 25)):
    """This trainer sits on a Rapidash."""
    from test_steeds import steed
    steed(f, i)
    f.gains = [None, None]
    f.act(i, 'interact', {'ride': 'on', 'id': 'land'})
    run(f, 2)
    assert f.players[i]['ride']['ph'] == 'ride', f.notices[i]
    f.players[i]['pos'] = f.players[i]['ride']['at'] = center(*at)


class Riders(unittest.TestCase):
    def test_a_friend_on_horseback_rides_on_through_every_scene(self):
        for way in ('fight', 'bread', 'flute', 'lullaby'):
            with self.subTest(way=way):
                f = game()
                f.players[1].update(pos=center(48, 26))
                riding(f, 1)
                run(f, 9)
                f.players[0].update(pos=center(52, 23))
                if way == 'lullaby':
                    lead(f, 'jigglypuff')
                    f.act(0, 'site', 'road')
                    self.assertTrue(run(f, 3, lambda: f.egg_scene))
                else:
                    wake(f, way)
                far, turn = 0, 0
                for n in range(2400):
                    a, at = list(f.players[1]['pos']), f.now
                    f.act(1, 'axis', [(1, 0), (0, 1), (-1, 0), (0, -1)][n//12 % 4])
                    f.tick(.05)
                    self.assertFalse(f.held(1) or f.dozing(1))
                    if not f.road_ready():  # afterwards they get off to hear what the others say
                        self.assertEqual('ride', f.players[1]['ride']['ph'])
                    far = max(far, dist(a, f.players[1]['pos']))
                    if f.panel[0]:
                        f.panel[0] = None
                    if FLOUR in f.flags and not f.mead_walk:
                        break
                self.assertIn(FLOUR, f.flags)
                self.assertLess(far, 40)
                self.assertTrue(clear(f.players[1]['pos'], MEADOW, f.walls(1, MEADOW)))

    def test_a_rider_gets_off_to_push_and_to_help(self):
        f = game()
        f.players[1].update(pos=center(50, 24))
        riding(f, 1)
        f.players[0].update(pos=center(53, 23))
        f.act(0, 'site', 'mead_push')
        run(f, .4)
        self.assertIn('mead_push', ids(f, 1))
        f.act(1, 'site', 'mead_push')
        self.assertTrue(run(f, 8, lambda: f.pushing(1)))
        self.assertFalse(f.players[1].get('ride'))
        f = game()
        f.players[1].update(pos=center(49, 24))
        riding(f, 1)
        wake(f, 'flute')
        n = f.road_move['n']
        f.act(1, 'site', 'mead_hand')
        self.assertTrue(run(f, 4, lambda: f.road_move['n'] > n and f.road_move['last'][1] > 0))

    def lies_down(self, way, at, phase='ride'):
        """The friend rides, or gets off, where it lies down."""
        f = game()
        f.grace = [1e9, 1e9]
        f.players[0].update(pos=center(20, 24))
        riding(f, 1)
        p, (x, y) = f.players[1], center(*at)
        p['pos'], p['ride']['at'] = [x, y], [x, y]
        if phase == 'off':
            f.act(1, 'interact', {'ride': 'off'})
            f.tick(.05)
        elif phase == 'hop':  # still in the air, on the way into it
            p['pos'], p['ride']['at'] = [x, y+60], [x, y+60]
            p['ride']['hop'], f.steed_hop_at[1] = [1, x, y+60, x, y, .5], f.now
        f.flags.update(road='1', road_method=way, mead_flour='-5')
        f.mead_make_room()
        return f, p

    def test_it_lies_down_where_a_rider_waits(self):
        for way in NAPS:
            for d in range(-3, 3):
                at = NAPS[way][0]+d, NAPS[way][1]
                if not clear(center(*at), MEADOW):
                    continue
                gone = 0
                for axis in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    f, p = self.lies_down(way, at)
                    start = list(p['pos'])
                    for _ in range(30):
                        f.act(1, 'axis', list(axis))
                        f.tick(.05)
                        self.assertTrue(clear(p['pos'], MEADOW, f.walls(1, MEADOW)), (way, d, axis))
                    self.assertEqual('ride', p['ride']['ph'])
                    self.assertLess(dist(p['pos'], p['ride']['at']), 1)
                    gone += dist(start, p['pos']) > 40
                self.assertGreaterEqual(gone, 2, (way, d))  # its body is on one side

    def test_it_lies_down_where_a_rider_gets_off_or_lands(self):
        for way in NAPS:
            for phase in ('off', 'hop'):
                f, p = self.lies_down(way, NAPS[way], phase)
                run(f, 2)
                self.assertTrue(clear(p['pos'], MEADOW, f.walls(1, MEADOW)), (way, phase))
                self.assertEqual(phase == 'hop', bool(p.get('ride')), way)

    def test_two_on_one_horse_make_room_together(self):
        f = game()
        f.grace = [1e9, 1e9]
        riding(f, 0)
        f.players[1]['pos'] = list(f.players[0]['pos'])
        f.act(1, 'interact', {'ride': 'join'})
        run(f, 2)
        self.assertEqual(1, f.rider_mate(0), f.notices)
        f.flags.update(road='1', road_method='bread', mead_flour='-5')
        for p in f.players:
            p['pos'], p['ride']['at'] = center(*NAPS['bread']), center(*NAPS['bread'])
        f.mead_make_room()
        self.assertEqual(f.players[0]['pos'], f.players[1]['pos'])
        run(f, .5)
        for p in f.players:
            self.assertEqual('ride', p['ride']['ph'])
            self.assertTrue(clear(p['pos'], MEADOW, f.walls(0, MEADOW)))


class NobodyInside(unittest.TestCase):
    """The people of the meadow and whoever sleeps in the mill are solid (field/somebody.py)."""

    def test_nobody_walks_into_them(self):
        f = game()
        met = 0
        for hour in (9, 12.5, 16, 19):
            clock(f, hour)
            run(f, 20)
            standing = [who['pos'] for who in f.mead_folk.values() if who['doing'] != 'home' and not who['moving']]
            self.assertTrue(standing)
            for pos in standing:
                self.assertIn(pos, f.people(MEADOW))
                self.assertTrue(clear(pos, MEADOW, f.road_walls(MEADOW)))
                f.players[0].update(pos=[pos[0]-72, pos[1]])
                f.players[1].update(pos=center(30, 40))
                if not clear(f.players[0]['pos'], MEADOW, f.walls(0, MEADOW)):
                    continue
                f.panel = [None, None]
                came = False
                for _ in range(30):
                    f.act(0, 'axis', [1, 0, 1])
                    f.tick_players(.05)
                    self.assertGreater(dist(pos, f.players[0]['pos']), 11, (hour, pos))
                    came |= dist(pos, f.players[0]['pos']) < 30
                met += came
        self.assertGreater(met, 3)

    def test_the_beds_of_the_mill(self):
        f = game()
        clock(f, 23)
        run(f, 20)
        self.assertEqual({tuple(center(*c)) for c in f.folk_walls(MILL)}, {tuple(p) for p in f.people(MILL)[-2:]})

    def test_the_partner_leaves_the_sight_of_snorlax_free(self):
        f = game()
        f.players[0].update(pos=center(53, 24))
        f.players[1].update(pos=center(20, 30))
        self.assertIsNone(f.road_attends(0))
        f.mead_paw = dict(seat=0, at=f.now)
        self.assertLess(f.road_attends(0)[0], f.paw_place()[0])
        self.assertIsNone(f.road_attends(1))
        f.mead_paw = None
        f.start_road_move('bread', (0,), 'show')
        self.assertIsNotNone(f.road_attends(0))
        self.assertIsNone(f.road_attends(1))


class Words(unittest.TestCase):
    def meet(self, key, hour, sky=''):
        f = game()
        clock(f, hour)
        for i in (0, 1):
            f.players[i].update(region=TIDE, pos=center(30, 30))
        run(f, 1)
        f.sky = sky or '晴'
        run(f, .2)
        return f, talk(f, 0, key)

    def test_the_first_meeting_fits_the_hour(self):
        f, text = self.meet(DUO, 9)
        self.assertIn('接着割', text)
        for hour in (12.5, 19, 22):
            f, text = self.meet(DUO, hour)
            self.assertNotIn('割', text)
        self.assertIn('赶鸟', self.meet(MAILI, 9)[1])
        self.assertNotIn('站在你旁边吃', self.meet(MAILI, 19)[1])
        self.assertNotIn('站那儿别动', self.meet(PU, 13)[1])
        for key in DAYS:
            seen = {self.meet(key, h)[1] for h in (9, 15 if key == SHU else 12.5, 19)}  # Xiaoshu is in for lunch
            self.assertEqual(3, len(seen), key)
            self.assertNotEqual(self.meet(key, 9)[1], self.meet(key, 18.02)[1])

    def lines(self, key, hour, sky='', n=8):
        f, _ = self.meet(key, hour, sky)
        return f, [talk(f, 0, key) for _ in range(n)]

    def test_what_they_say_fits_the_hour_and_the_rain(self):
        self.assertIn('上午', ''.join(self.lines(PU, 9)[1]))
        self.assertNotIn('上午', ''.join(self.lines(PU, 15)[1]))
        rain = sorted(RAIN)[0]
        f, said = self.lines(DUO, 9, rain)
        self.assertIn('收了', ''.join(said))
        self.assertNotIn('一刀', ''.join(said))
        self.assertNotEqual('cut', f.folk_point(dict(id=DUO))['doing'])
        f, said = self.lines(MAILI, 9, rain)
        self.assertIn('帽子底下', ''.join(said))
        self.assertNotEqual('scare', f.folk_point(dict(id=MAILI))['doing'])

    def test_on_the_way_they_do_not_talk_about_their_work(self):
        f = game()
        met(f)
        clock(f, 17.9)
        run(f, 1)
        clock(f, 18.01)
        run(f, .5)
        for key in DAYS:
            self.assertEqual('walk', f.folk_of(key)['doing'])
            words = [line for doing, rows in meadow_folk.LINES[key].items() if doing not in ('walk', 'home')
                     for line in rows]
            for _ in range(3):
                said = talk(f, 0, key)
                self.assertFalse([w for w in words if w in said], (key, said))

    def test_a_duo_never_says_more_than_four_characters_at_once(self):
        said = [w for rows in meadow_folk.LINES[DUO].values() for w in rows if '「' not in w]
        said += list(meadow_folk.NEWS[DUO].values())
        said += [w for rows in meadow_folk.MEET[DUO].values() for who, w in rows if who == NAMES[DUO]]
        for line in said:
            for part in filter(None, re.split('[，。！？……、]', line)):
                self.assertLessEqual(len(part), 4, line)

    def test_the_snack_remembers_a_promise_only_after_the_battle(self):
        for way in NAPS:
            f = game()
            f.flags.update(road='1', road_method=way, mead_flour='-5')
            f.life.bags[0]['bread'] = 1
            f.road_snack(0, 'road')
            f.tick(.05)
            self.assertEqual(way == 'fight', '说好' in str(f.actions(0)['text']), way)

    def test_the_flute_line_about_pushing_needs_a_push(self):
        for push in (False, True):
            f = game()
            if push:
                f.players[0].update(pos=center(53, 23))
                f.act(0, 'site', 'mead_push')
                run(f, 5)
            wake(f, 'flute')
            run(f, 60, f.road_ready)
            self.assertTrue(told(f))
            self.assertEqual(push, '推了半天' in str(f.actions(0)['text']))

    def test_xiaosui_tells_her_trouble_once(self):
        f = game()
        f.players[0].update(pos=center(53, 24))
        f.players[1].update(pos=center(20, 30))
        f.act(0, 'site', 'road')
        run(f, .3)
        self.assertIn('你们也过不去', str(f.actions(0)['text']))
        self.assertEqual(f.panel[0], f.panel[1])
        for i in (0, 1):
            f.act(i, 'heard', f.panel[i][1])  # both read along, each on their own page
        f.panel = [None, None]
        f.listen = [None, None]
        for i in (0, 1):
            self.assertNotIn('你们也过不去', girl(f, i))
        restart(f)
        self.assertNotIn('你们也过不去', girl(f))
        f = game()
        for i in (0, 1):
            self.assertIn('你们也过不去', girl(f, i))
            self.assertNotIn('你们也过不去', girl(f, i))

    def test_an_old_save_does_not_know_who_heard_her_and_tells_each_once_more(self):
        f = game()
        f.flags['meadow_mill'] = '1'
        restart(f)
        for i in (0, 1):
            self.assertIn('你们也过不去', girl(f, i))
            self.assertNotIn('你们也过不去', girl(f, i))

    def test_while_it_wakes_she_no_longer_counts_its_snores(self):
        f = game()
        girl(f)
        wake(f, 'flute')
        said = {girl(f) for _ in range(4)}
        self.assertFalse([s for s in said if '呼噜' in s or '讲道理' in s or '奶酪' in s], said)

    def test_whoever_finds_the_flute_plays_it(self):
        def heads(seat, **flags):
            f = game()
            f.flags.update(flags)
            f.players[seat].update(pos=center(33, 20))
            f.road_solve(seat, 'flute', 'help')
            return f.mead_says
        far = heads(1)
        self.assertEqual({'B'}, {row[0] for row in far})  # the friend at the lane is too far away
        self.assertIn('噗', far[0][2])
        self.assertIn('它听见了', far[-1][2])
        self.assertNotIn('呼噜声', heads(0, road='1', road_method='bread', mead_flour='-5')[-1][2])
        f = game()
        for i in (0, 1):
            f.players[i].update(pos=center(33+i, 20))
        f.road_solve(1, 'flute', 'help')
        self.assertEqual(['B', 'A', 'B', 'A'], [row[0] for row in f.mead_says])

    def test_after_work_nobody_is_late_for_work(self):
        for known in ((), (MAILI,)):
            f = game()
            clock(f, 17.5)
            run(f, 2)
            if known:
                met(f, *known)
            for seen in f.seen:
                seen['told:mead_news:'+MAILI+':asleep'] = '1'
            clock(f, 18.1)
            run(f, 1)
            self.assertEqual('walk', f.folk_doing(MAILI))
            words = [talk(f, 0, MAILI) for _ in range(1 if not known else 4)]
            self.assertNotRegex(''.join(words), '迟到')
            self.assertRegex(words[0] if not known else ''.join(words), '下班|回家|明天')

    def test_nobody_looks_for_snorlax_once_it_travels_with_the_team(self):
        f = game()
        clock(f, 7)
        f.flags.update(road='1', road_method='fight', mead_flour='-5', meadow_met='1')
        met(f)
        f.shared_story_claimed = lambda key: key == 'road'
        for key in DAYS:
            self.assertIn(meadow_folk.NEWS[key]['gone'], talk(f, 0, key))
        for _ in range(3):
            self.assertNotRegex(girl(f), '睡路边|做操')

    def test_the_tree_is_mentioned_once(self):
        f = game()
        f.flags.update(road='1', road_method='bread', mead_flour='-5')
        f.story_regions = lambda: {MEADOW, RANCH, TIDE, Z('mist_pines')}
        self.assertEqual([True, True, False, False], ['磨坊正南' in girl(f, i) for i in (0, 1, 0, 1)])

    def test_what_one_reads_does_not_change_when_the_friend_opens_the_talk(self):
        f = game()
        f.flags['meadow_met'] = '1'
        f.players[0].update(pos=center(53, 24))
        for key in ('road', PU):
            f.panel, f.mead_folk = [None, None], {}
            f.ticket += 2
            f.panel[0] = (key, f.ticket-1)
            f.road_opened_panel(0, key)
            before = str(f.actions(0)['text'])
            f.panel[1] = (key, f.ticket)
            f.players[1].update(pos=center(53, 23))
            f.road_opened_panel(1, key)
            for _ in range(3):
                f.actions(1)
                self.assertEqual(before, str(f.actions(0)['text']), key)


class ToldToEach(unittest.TestCase):
    """What matters is told to each trainer until they have read it to the end, whatever the other knows."""
    def read(self, f, i, key, out=True):
        f.panel = [None, None]
        f.ticket += 1
        f.panel[i] = (key, f.ticket)
        f.road_opened_panel(i, key)
        point = f.actions(i)
        if out:
            f.act(i, 'heard', f.ticket)
        f.panel = [None, None]
        return str(point['text'])

    def apart(self):
        f = game()
        f.flags['meadow_met'] = '1'
        f.players[0]['pos'] = center(53, 24)
        f.players[1].update(region=TIDE, pos=center(30, 30))
        return f

    def test_the_friend_who_comes_later_sees_snorlax_for_the_first_time(self):
        f = self.apart()
        first = SLEEPING[0][1]
        self.assertIn(first, self.read(f, 0, 'road', out=False))
        self.assertIn(first, self.read(f, 0, 'road'))
        self.assertNotIn(first, self.read(f, 0, 'road'))
        self.assertIn(first, self.read(f, 1, 'road'))

    def test_the_clue_about_the_flute_is_told_to_each(self):
        f = self.apart()
        met(f)
        clue = meadow_folk.NEWS[PU]['asleep']
        self.assertIn(clue, self.read(f, 0, PU, out=False))
        self.assertIn(clue, self.read(f, 0, PU))
        self.assertNotIn(clue, self.read(f, 0, PU))
        self.assertIn(clue, self.read(f, 1, PU))

    def test_everybody_introduces_themselves_to_each(self):
        for key in DAYS:
            f = self.apart()
            meets = [str(row[1]) for row in meadow_folk.MEET[key][f.folk_moment(key, meadow_folk.MEET[key])]]
            for i in (0, 1):
                self.assertIn(meets[0], self.read(f, i, key), key)
                self.assertNotIn(meets[0], self.read(f, i, key), key)

    def test_xiaosui_tells_her_trouble_to_each_and_not_twice(self):
        f = self.apart()
        f.flags.pop('meadow_met')
        trouble = XIAOSUI[0]
        self.assertIn(trouble, girl(f, 0))
        self.assertNotIn(trouble, girl(f, 0))
        self.assertIn(trouble, girl(f, 1))
        f.seen[0].pop('told:mead_trouble')
        f.seen[0]['told:mead_sleeps_her'] = '1'  # she told it beside Snorlax
        self.assertNotIn(trouble, girl(f, 0))

    def test_a_friend_who_joins_gets_all_of_it_and_both_have_heard(self):
        f = self.apart()
        f.seen[0]['told:mead_sleeps'] = '1'
        f.players[1].update(region=MEADOW, pos=center(53, 25))
        f.ticket += 1
        f.panel[0] = ('road', f.ticket)
        f.actions(0)
        f.tick_dialogue()
        self.assertEqual(0, f.listen[1])
        self.assertIn(SLEEPING[0][1], str(f.point_of(1)['text']))
        f.act(1, 'heard', f.ticket)
        self.assertNotIn(SLEEPING[0][1], self.read(f, 1, 'road'))

    def test_who_still_reads_when_the_road_opens_hears_the_end_afterwards(self):
        f = self.apart()
        f.flags.update(road='1', road_method='bread', mead_flour='0')
        f.mead_open, f.mead_result, f.mead_watched = f.now, [0], [0]
        f.players[0]['pos'] = center(50, 25)
        f.panel[0] = (PU, f.ticket)
        for _ in range(40):
            f.now += 1
            f.tick_result()
        self.assertEqual([0], f.mead_result)
        f.panel[0] = None
        f.tick_result()
        self.assertEqual('meadow_result', f.panel[0][0])


class PageStillOpen(unittest.TestCase):
    """The friend read along and has not closed the page yet: that is no other business."""
    def left_open(self, f, key='road'):
        """The talk both read, closed by the first."""
        f.ticket += 1
        panel = key, f.ticket
        f.panel[0], f.panel[1] = None, panel
        f.listen[1], f.mirror[1] = 0, panel
        f.leftover[1] = dict(ticket=f.ticket, text='', buttons=[])

    def test_the_lullaby_of_the_lane_takes_the_reader_along(self):
        f = game()
        run(f, 9)
        for i in (0, 1):
            f.players[i].update(pos=center(52+i, 23))
        lead(f, 'jigglypuff')
        f.act(0, 'site', 'road')
        self.assertTrue(run(f, 3, lambda: f.egg_scene and f.mead_song))
        self.left_open(f)
        self.assertEqual([0, 1], f.lullaby_ears(0))
        self.assertTrue(run(f, 20, lambda: f.dozing(0) and f.dozing(1)))
        self.assertIsNone(f.panel[1])

    def test_singing_again_waits_for_the_turn_of_each(self):
        for own in (False, True):
            f = game()
            f.flags.update(road='1', road_method='bread', mead_flour='-5')
            x, y = NAPS['bread'][0] if isinstance(NAPS['bread'][0], tuple) else NAPS['bread']
            for i in (0, 1):
                f.players[i].update(pos=center(x, y))
            f.mead_song = f.now
            f.mead_later = [(f.now, 0), (f.now, 1)]
            self.left_open(f)
            if own:
                f.listen[1] = f.mirror[1] = f.leftover[1] = None
            f.tick_lullaby()
            self.assertTrue(f.dozing(0))
            self.assertEqual(own, not f.dozing(1))
            self.assertEqual(own, bool(f.panel[1]))

    def test_the_reader_has_watched_the_road_open(self):
        f = game()
        for i in (0, 1):
            f.players[i].update(pos=center(50, 24+i))
        self.left_open(f)
        f.road_move = dict(seats=[0, 1])
        f.road_opened()
        self.assertEqual([0, 1], f.mead_watched)


class ButtonsAndWords(unittest.TestCase):
    """What somebody says, does and offers never contradict each other."""
    SHOWN = {PU: ('wind', 'pipe'), DUO: ('cut',), MAILI: ('scare', 'feed', 'rest'),
             SHU: ('spin', 'old')}
    REFUSED = '收了|歇着|别碰|坐满了|不赶|下雨|睡着|草帽底下'

    def test_every_person_at_every_hour_in_every_weather(self):
        f = game()
        f.players[0].update(region=TIDE, pos=center(30, 30))
        f.players[1].update(region=TIDE, pos=center(30, 30))
        offered = set()
        for n in range(48):
            clock(f, n/2+.02)
            f.tick(.05)
            for sky in ('晴', '薄雾', *sorted(RAIN)):
                f.sky = sky
                for key in DAYS:
                    for walks in (False, True):
                        who = f.folk_of(key)
                        doing, who['doing'] = who['doing'], 'walk' if walks else who['doing']
                        f.seen[0].pop('told:mead_meet:'+key, None)
                        for _ in range(5):
                            f.ticket += 1
                            f.panel[0] = (key, f.ticket)
                            view = f.actions(0)
                            if any(cmd == 'together' for cmd, _ in view['buttons']):
                                at = (key, n/2, sky, str(view['text']))
                                offered.add(key)
                                self.assertIn(f.folk_doing(key), self.SHOWN[key], at)
                                self.assertNotRegex(str(view['text']), self.REFUSED if key != PU else '睡着', at)
                            f.panel[0] = None
                        who['doing'] = doing
        self.assertEqual(set(DAYS), offered)

    def test_mailis_birds_sit_under_his_hat_in_the_evening_rain(self):
        f = game()
        f.players[0].update(region=TIDE, pos=center(30, 30))
        f.players[1].update(region=TIDE, pos=center(30, 30))
        for hour in (18.6, 19.5, 20.7):
            clock(f, hour)
            run(f, .1)
            f.folk_of(MAILI)['doing'] = 'rest'
            for sky in sorted(RAIN):
                f.sky = sky
                self.assertEqual('wet', f.folk_doing(MAILI))
                f.seen[0].pop('told:mead_meet:'+MAILI, None)
                for _ in range(6):
                    said = str(f.folk_rows(0, MAILI))
                    self.assertNotRegex(said, '看见我的鸟|想它们了|赶走了')

    def test_nobody_speaks_about_a_face_inside_a_helmet(self):
        f = game()
        f.flags.update({'road': '1', 'road_method': 'lullaby', 'meadow_met': '1'})
        f.draw_faces('middle', [0, 1])
        f.players[0]['outfit'] = 'knight'
        self.assertNotIn('脸上', str([f.folk_news(0, PU), *(f.folk_rows(0, PU) for _ in range(5))]))
        self.assertIn('脸上', str(f.folk_rows(1, PU, 'news', f.folk_news(1, PU))))

    def test_a_shower_does_not_take_the_button_from_an_open_page(self):
        f = game()
        run(f, .3)
        f.sky = '晴'
        f.ticket += 1
        f.panel[0] = (MAILI, f.ticket)
        before = f.actions(0)['buttons']
        f.sky = sorted(RAIN)[0]
        self.assertEqual(before, f.actions(0)['buttons'])
        self.assertTrue(before)

    def test_maili_is_late_for_lunch_and_not_for_work_at_eleven(self):
        f = game()
        clock(f, 10.9)
        run(f, 1)
        clock(f, 11.02)
        run(f, .3)
        self.assertEqual('walk', f.folk_doing(MAILI))
        self.assertIn('开饭', talk(f, 0, MAILI))
        clock(f, 14.02)
        f.seen[0].pop('told:mead_meet:'+MAILI)
        run(f, .3)
        self.assertIn('上班', talk(f, 0, MAILI))

    def test_a_page_stays_while_the_friend_talks_to_everybody(self):
        f = game()
        met(f)
        f.ticket += 1
        f.panel[0] = (MAILI, f.ticket)
        before = str(f.actions(0)['text'])
        for _ in range(12):
            f.ticket += 1
            f.panel[1] = (PU, f.ticket)
            f.actions(1)
        self.assertEqual(before, str(f.actions(0)['text']))
        self.assertLess(len(f.mead_pages), 40)


class WhoHearsAboutIt(unittest.TestCase):
    """The page after the scene is for those who watched, the journal for both."""
    def play(self, way, friend):
        f = game()
        f.flags['flute'] = '1'
        friend(f)
        if way == 'lullaby':
            run(f, 9)
            f.players[0].update(pos=center(52, 23))
            lead(f, 'jigglypuff')
            f.act(0, 'site', 'road')
            self.assertTrue(run(f, 3, lambda: f.egg_scene))
        else:
            wake(f, way)
        opened = [False, False]
        for _ in range(900):
            f.tick(.1)
            opened = [a or bool(p and p[0] == 'meadow_result') for a, p in zip(opened, f.panel)]
            if f.road_ready() and not f.mead_result and f.now-f.mead_open > 2:
                break
        return f, opened

    def test_a_friend_elsewhere_or_far_away_only_gets_the_journal(self):
        for way in ('bread', 'flute', 'fight', 'lullaby'):
            for where in (dict(region=TIDE, pos=center(30, 30)), dict(pos=center(20, 24))):
                f, opened = self.play(way, lambda f: f.players[1].update(where))
                self.assertEqual([True, False], opened, way)
                for i in (0, 1):
                    self.assertIn(f.flags['road'], [str(line) for line in f.log[i]], (way, i))

    def test_nobody_gets_off_a_horse_for_it(self):
        def friend(f):
            riding(f, 1, (50, 25))
        f, opened = self.play('flute', friend)
        self.assertEqual([True, False], opened)
        self.assertEqual('ride', f.players[1]['ride']['ph'])

    def test_whoever_reads_hears_it_afterwards(self):
        f = game()
        wake(f, 'flute')
        self.assertTrue(run(f, 60, lambda: f.road_move['phase'] == 'leave'))
        f.ticket += 1
        page = f.panel[1] = (PU, f.ticket)
        f.offered[1] = f.passed[0] = f.ticket  # the friend does not listen in
        self.assertTrue(run(f, 60, f.road_ready))
        run(f, 8)
        self.assertEqual(page, f.panel[1])
        f.panel[1] = None
        run(f, .3)
        self.assertEqual('meadow_result', f.panel[1][0])

    def test_no_button_offers_a_battle_during_the_song(self):
        f = game()
        run(f, 9)
        lead(f, 'jigglypuff')
        spot = lambda i: next((s for s in f.trip_view(i)['spots'] if s['id'] == 'road'), None)
        self.assertEqual('唱首歌', str(spot(0)['verb']))
        f.act(0, 'site', 'road')
        self.assertTrue(run(f, 3, lambda: f.egg_scene))
        for _ in range(1200):
            for i in (0, 1):
                s = spot(i)
                self.assertTrue(not s or s.get('roadMoving') or f.road_ready(), s)
            f.tick(.1)
            if f.road_ready():
                break
        self.assertTrue(f.road_ready())

    def test_a_lost_battle_is_forgotten_once_it_has_woken(self):
        f = game(solo=True)
        f.road_lost(0, 0)
        f.panel[0] = None
        wake(f, 'fight')
        self.assertEqual([], f.words[0])

    def test_the_note_about_the_journal_waits_until_it_has_gone_past(self):
        f = game()
        run(f, 9)
        lead(f, 'jigglypuff')
        f.act(0, 'site', 'road')
        self.assertTrue(run(f, 3, lambda: f.egg_scene))
        seen = []
        for _ in range(1200):
            f.tick(.1)
            for i in (0, 1):
                note = f.view(i).get('notice')
                if note and '路上的事' in str(note[1]) and i not in seen:
                    self.assertTrue(f.road_ready())
                    at = f.mead_walk_point() if f.mead_walk else None
                    self.assertFalse(at and dist(at[0], f.players[i]['pos']) < 8*24, i)
                    seen.append(i)
            if len(seen) == 2:
                break
        self.assertEqual([0, 1], sorted(seen))


class WhileSomebodySings(unittest.TestCase):
    """Nothing wild comes between the song and its end, and Snorlax wakes only once."""
    def sing(self, solo=False, friend=(52, 24)):
        f = game(solo=solo)
        run(f, 9)
        f.players[0].update(pos=center(52, 23))
        f.players[1].update(pos=center(*friend))
        lead(f, 'jigglypuff')
        return f

    def begin(self, f):
        f.act(0, 'site', 'road')
        self.assertTrue(run(f, 3, lambda: f.egg_scene))

    def beside(self, f, i):
        m = next(m for m in f.local[MEADOW].values() if not m.get('water'))
        x, y = f.players[i]['pos']
        m.update(down=0, wary=0)
        for dx, dy in ((-24, 24), (24, 24), (-24, 0), (24, 0), (0, 24), (0, -24)):
            m['pos'] = [x+dx, y+dy]
            if f.capture(i, m):
                return m
        self.fail('no room beside the trainer')

    def test_no_wild_battle_and_no_ball_during_the_song(self):
        for solo in (True, False):
            f = self.sing(solo)
            self.begin(f)
            for _ in range(400):
                if f.egg_scene['home'] is not None:
                    break  # Snorlax is up, and the singer turns to go
                for i in (0,) if solo else (0, 1):
                    f.cooldown[i] = 0
                    balls = dict(f.life.bags[i])
                    self.assertTrue(f.view(i)['trip']['hush'][i])
                    for action in ('challenge', 'throw'):
                        f.act(i, action, self.beside(f, i)['id'])
                    self.assertEqual([None, None], f.fights)
                    self.assertEqual(balls, dict(f.life.bags[i]))
                f.tick(.1)
            self.assertEqual('lullaby', f.flags.get('road_method'))
            self.assertTrue(run(f, 60, f.road_ready))
            self.assertFalse(f.hushed(0))

    def test_the_two_wake_up_and_step_out_of_its_way(self):
        for solo in (True, False):
            f = self.sing(solo)
            self.begin(f)
            self.assertTrue(run(f, 60, lambda: f.mead_walk))
            for i in (0, 1):
                self.assertLess(dist(f.players[i]['pos'], center(*BACK[i])), 3)

    def test_a_friend_far_away_still_fights(self):
        f = self.sing(friend=(12, 30))
        self.begin(f)
        self.assertEqual([True, False], f.view(0)['trip']['hush'])
        f.act(1, 'challenge', self.beside(f, 1)['id'])
        self.assertTrue(f.fights[1])
        self.assertTrue(f.egg_scene)

    def test_a_duel_waits_for_the_end_of_the_song(self):
        for i in (0, 1):  # the singer, and the friend who listens
            f = self.sing()
            self.begin(f)
            for _ in range(8):
                f.notices[i] = None
                f.act(i, 'duel', None)
                self.assertIn('正唱着', str(f.notices[i]))
                run(f, 1)
                self.assertTrue(f.egg_scene)
            self.assertEqual([None, None], f.fights)
            self.assertTrue(run(f, 60, f.road_ready))
            self.assertEqual('lullaby', f.flags.get('road_method'))

    def test_waking_snorlax_is_a_scene_for_those_near_it(self):
        f = game()
        run(f, 9)
        f.players[0].update(pos=center(50, 24))
        f.players[1].update(pos=center(12, 30))
        f.flags.update(road='1', road_method='bread')
        f.start_road_move('bread', [0])
        self.assertIn(MEADOW, f.road_playing())
        self.assertEqual([True, False], [bool(f.hushed(i)) for i in (0, 1)])
        f.act(1, 'challenge', self.beside(f, 1)['id'])
        self.assertTrue(f.fights[1])  # far away one goes on
        # It counts from where Snorlax is now, not from where it lay.
        f.road_move['phase'] = 'leave'
        f.mead_walk = dict(at=f.now, path=[center(14, 30), center(16, 30)], long=48)
        f.fights[1] = None
        self.assertEqual([False, True], [bool(f.mead_hushed(i)) for i in (0, 1)])
        # The result of the battle is still being read.
        f.mead_walk, f.road_move['phase'] = None, 'wait'
        self.assertFalse(f.mead_hushed(0))

    def test_the_cart_is_a_scene_where_it_rolls(self):
        f = game()
        f.players[0].update(pos=center(50, 24))
        f.players[1].update(pos=center(38, 24))
        self.assertIsNone(f.cart_point())
        f.mead_cart = f.now
        self.assertEqual([True, False], [bool(f.mead_hushed(i)) for i in (0, 1)])
        f.mead_cart = f.now-f.cart_time()+.1
        self.assertLess(dist(f.cart_point(), center(59, 24)), 24)
        f.players[0].update(pos=center(48, 24))
        self.assertFalse(f.mead_hushed(0))

    def test_an_egg_on_another_map_changes_nothing_here(self):
        f = game()
        f.start_road_move('bread', [0], 'show')
        f.players[0].update(pos=center(50, 24))
        for zone, here in ((TIDE, False), (MEADOW, True)):
            f.egg_scene = dict(egg=mock.Mock(z=zone, id='other', hush=''), home=None, seat=1, cast={})
            self.assertEqual(here, f.mead_egg())
            self.assertEqual(not here, bool(f.road_playing()))
            self.assertEqual(not here, f.road_holds(0))

    def test_wild_partners_leave_the_stage(self):
        f = self.sing()
        self.begin(f)
        m = self.beside(f, 0)
        f.local[MEADOW] = {k: v for k, v in f.local[MEADOW].items() if v is m}  # nobody in its way by chance
        m.update(home=center(46, 27), pos=center(50, 26))
        was = dist(m['pos'], center(52, 24))
        run(f, 3)
        self.assertGreater(dist(m['pos'], center(52, 24)), was+40)

    def test_singing_again_is_left_in_peace_too(self):
        f = game()
        f.flags.update(road='1', road_method='lullaby', mead_flour='-5')
        for i in (0, 1):
            f.players[i].update(pos=center(7+i, 32))
        run(f, 9)
        lead(f, 'jigglypuff')
        f.sing(0)
        self.assertTrue(f.mead_later)
        self.assertTrue(f.left_alone(0))
        for _ in range(60):
            f.tick(.1)
            f.cooldown[1] = 0
            if f.mead_later:
                f.act(1, 'challenge', self.beside(f, 1)['id'])
                self.assertEqual([None, None], f.fights)
        run(f, 20)
        f.act(1, 'challenge', self.beside(f, 1)['id'])
        self.assertTrue(f.fights[1])

    def test_an_interrupted_song_is_offered_again(self):
        for late in (1, 9, 15):
            f = self.sing()
            self.begin(f)
            run(f, late)
            f.players[0].update(pos=center(30, 24))  # walks away in the middle
            self.assertTrue(run(f, 12, lambda: not f.egg_scene))
            self.assertNotIn('road', f.flags)
            f.players[0].update(pos=center(52, 23))
            offered = lambda: any(str(s.get('verb')) == '唱首歌' for s in f.trip_view(0)['spots'] if s['id'] == 'road')
            self.assertTrue(run(f, 12, offered), late)
            self.begin(f)
            self.assertTrue(run(f, 60, f.road_ready))
            self.assertEqual('lullaby', f.flags['road_method'])

    def test_the_friend_cannot_wake_it_a_second_time(self):
        f = game()
        run(f, 9)
        f.life.bags[1]['bread'] = 1
        f.players[1].update(pos=center(52, 24))
        f.act(1, 'site', 'road')
        run(f, .5)
        self.assertTrue(f.actions(1)['buttons'])
        f.panel[0] = None
        f.players[0].update(pos=center(52, 23))
        lead(f, 'jigglypuff')
        self.begin(f)
        ticket = f.panel[1][1]
        self.assertEqual([], f.actions(1)['buttons'])
        for cmd in ('fight', 'coop', 'snack', 'help'):
            f.act(1, 'resolve', [ticket, cmd])
        f.begin_trial(1, 'road', False)
        self.assertEqual([None, None], f.fights)
        self.assertIsNone(f.road_move)

    def test_a_song_wakes_nobody_who_is_awake(self):
        f = self.sing()
        self.begin(f)
        f.flags.update(road='1', road_method='fight')
        f.lullaby_wakes()
        self.assertEqual('fight', f.flags['road_method'])
        self.assertIsNone(f.road_move)


class NobodyWalksThroughIt(unittest.TestCase):
    def test_a_day_around_the_sleeping_snorlax(self):
        for way in NAPS:
            f = game()
            f.players[0].update(pos=center(30, 24))
            f.players[1].update(pos=center(31, 24))
            f.flags.update(road='1', road_method=way, mead_flour='-5')
            f.mead_make_room()
            walls = set(f.nap_cells())
            day = None
            for _ in range(1920):
                f.tick(.25)  # nobody crosses a cell in this time
                if day != (day := f.wild_days['windmill_meadow']):
                    # Wild partners stay near home; those who live far away only cost time.
                    for m in [m for m in f.local[MEADOW].values() if dist(m['home'], center(*NAPS[way])) > 9*24]:
                        f.take(m)
                    self.assertTrue(f.local[MEADOW], way)
                inside = [k for k in DAYS if cell(f.folk_of(k)['pos']) in walls]
                r = f.life.residents[5]
                inside += ['xiaosui'] if r.z == MEADOW and cell(r.pos) in walls else []
                inside += [m['key'] for m in f.local[MEADOW].values() if cell(m['pos']) in walls]
                self.assertFalse(inside, (way, f.life.hour(f.now)))

    def test_the_creatures_of_a_new_day_are_not_born_under_it(self):
        for way in NAPS:
            f = game()
            f.flags.update(road='1', road_method=way, mead_flour='-5')
            clock(f, 23.9)
            run(f, 1)
            day = f.wild_days['windmill_meadow']
            spawn = f.spawn
            f.spawn = lambda z, spot, key=None: spawn(z, center(*NAPS[f.road_way()]) if z == MEADOW else spot, key)
            self.assertTrue(run(f, 8, lambda: f.wild_days['windmill_meadow'] != day))
            self.assertTrue(f.local[MEADOW])
            inside = [m['key'] for m in f.local[MEADOW].values() if cell(m['pos']) in f.nap_cells()]
            self.assertFalse(inside, way)

    def test_nobody_has_a_post_where_others_use_the_swings(self):
        swing = SPOTS['mead_swing']
        (sx, sy), (left, right) = swing['at'], swing['wide']
        for key, day in DAYS.items():
            for hour, (x, y), _ in day:
                self.assertFalse(sx+left <= x <= sx+right and abs(y-sy) <= 1, (key, hour, x, y))
                self.assertTrue(clear(center(x, y), MEADOW), (key, hour, x, y))

    def test_nobody_has_a_post_behind_the_oak_or_walks_there(self):
        # The crown hides the cells of BEHIND_OAK: one could not see who speaks, nor Maili's birds.
        for key, day in DAYS.items():
            for hour, (x, y), _ in day:
                self.assertFalse(BEHIND_OAK & {(x+d, y) for d in (-1, 0, 1)}, (key, hour))
        f = game()
        for hour in (5.9, 10.9, 13.9, 17.9, 20.9, 5.9):
            clock(f, hour)
            for _ in range(500):
                f.tick(.1)
                for key in DAYS:
                    self.assertNotIn(cell(f.folk_of(key)['pos']), BEHIND_OAK, (key, hour))

    def test_the_journal_leads_to_its_belly_and_to_the_push_from_afar(self):
        for way, (key, done) in itertools.product((*NAPS, None), (
                ('mead_belly', lambda f: f.mead_hop[0]), ('mead_push', lambda f: f.mead_shove[0]))):
            if (way is None) != (key == 'mead_push'):
                continue
            f = game()
            if way:
                f.flags.update(road='1', road_method=way, mead_flour='-5')
            clock(f, 21)  # it sleeps
            f.grace = [1e9, 1e9]
            f.players[0]['pos'], f.players[1]['pos'] = center(36, 25), center(37, 25)
            self.assertIn(key, ids(f, 0))
            f.act(0, 'site', key)
            self.assertTrue(f.paths[0], way)
            self.assertTrue(run(f, 25, lambda: done(f)), (way, key))
            self.assertFalse(f.panel[0], way)

    def test_the_partners_leave_the_hollow_to_the_two_who_lie_in_it(self):
        f = game()
        f.players[0]['pos'], f.players[1]['pos'] = center(53, 16), center(56, 16)
        for i in range(2):
            f.act(i, 'interact', {'play': 'mead_nest'})
        self.assertTrue(run(f, 10, lambda: all(f.rest)))
        self.assertEqual([center(54, 15)]*2, [f.attention(i) for i in range(2)])

    def test_what_somebody_did_is_said_by_the_one_who_did_it(self):
        pushed = {(0,): 'A', (1,): 'B', (0, 1): 'A'}
        for seats, who in pushed.items():
            f = game()
            f.solo = False
            f.flags['meadow_met'] = '1'
            f.players[0]['pos'], f.players[1]['pos'] = center(53, 23), center(53, 24)
            for i in seats:
                f.act(i, 'site', 'mead_push')
            self.assertEqual(['AB'[i] for i in seats], list(f.flags['mead_tried']))
            f.flags.update(road='1', road_method='flute')
            f.mead_watched = [0, 1]
            for i in range(2):
                self.assertIn((who, FLUTE_PUSHED), f.result_rows(i), seats)
            f.flags['mead_tried'] = '1'  # an old save does not say who it was
            self.assertNotIn(FLUTE_PUSHED, [line for _, line in f.result_rows(0)])
        for i, key in itertools.product(range(2), DAYS):  # and the one who came is the one they answer
            f = game()
            f.solo = False
            x, y = cell(f.folk_of(key)['pos'])
            for p in f.players:
                p['pos'] = center(x, y+1)
            heroes = {who for who, _ in f.folk_rows(i, key, 'meet')} & {'A', 'B'}
            self.assertEqual({'AB'[i]}, heroes, key)

    def test_nobody_says_the_same_twice_running(self):
        for sky, hour in itertools.product(('晴', '小雨', '雷雨'), range(24)):
            f = game()
            f.flags.update({'mead_met:'+key: '1' for key in DAYS})
            for p in f.players:
                p['region'] = RANCH
            clock(f, hour+.5)
            f.tick(.05)
            f.sky = sky
            for key in (*DAYS, MAILI_BED, SHU_MILL):
                for walks in (False, True):
                    if walks and key in DAYS:
                        f.mead_folk[key]['doing'] = 'walk'
                    said = [f.folk_rows(0, key) for _ in range(4)]
                    for a, b in zip(said, said[1:]):
                        self.assertNotEqual(a, b, (key, sky, hour, walks))
            for road in (False, True):
                if road:
                    f.flags.update(road='1', road_method='bread', mead_flour='-5')
                said = []
                for _ in range(4):
                    said.append(f.mill_rows(0))
                    f.folk_next(0, 'mill')
                for a, b in zip(said, said[1:]):
                    self.assertNotEqual(a, b, ('mill', sky, hour, road))

    def test_from_below_its_face_nobody_walks_into_its_head(self):
        """Its head is 24 pixels round, 52 to the left of the middle (windmill_meadow_snorlax.js). Those
        who come up to it stop below it, where they can say hello, or pass beside it."""
        for way in NAPS:
            f = game()
            f.flags.update(road='1', road_method=way, mead_flour='-5')
            clock(f, 21)  # it sleeps until all of this is over
            f.players[1].update(pos=center(40, 22))
            (x, y), walls, met = center(*NAPS[way]), f.walls(0, MEADOW), 0
            f.grace = [1e9, 1e9]  # nothing wild comes in between
            for low in (60, 36, 24):
                for col in range(-110, 34, 4):
                    f.stop(0)
                    f.players[0]['pos'] = [x+col, y+low]
                    if not clear(f.players[0]['pos'], MEADOW, walls):
                        continue
                    hello = False
                    for _ in range(50):
                        f.act(0, 'axis', [0, -1])
                        f.tick(.05)
                        u, v = f.players[0]['pos']
                        self.assertFalse(-80 < u-x < 24 and -22 < v-y < 12, (way, col, low, u-x, v-y))
                        hello |= 'mead_paw' in ids(f, 0)
                    if -84 < f.players[0]['pos'][0]-x < 24 and abs(f.players[0]['pos'][1]-y) < 20:
                        self.assertTrue(hello, (way, col, low))
                        met += 1
            self.assertGreater(met, 10, way)

    def test_nobody_stands_inside_its_body(self):
        """Whoever walks up from behind or from a side stays where the picture hides their feet at most: it
        is a ball 46 wide and up to 72 high (windmill_meadow_snorlax.js), beside a head of 24."""
        for way in NAPS:
            f = game()
            f.flags.update(road='1', road_method=way, mead_flour='-5')
            clock(f, 21)
            f.grace = [1e9, 1e9]
            f.players[1].update(pos=center(40, 22))
            x, y = center(*NAPS[way])
            for a, b in ((-60, -100), (-24, -110), (8, -110), (40, -100), (-110, -40), (110, -40), (100, -70)):
                for aim in ((8, -30), (-50, -26)):
                    f.stop(0)
                    f.players[0]['pos'] = [x+a, y+b]
                    if not clear(f.players[0]['pos'], MEADOW, f.walls(0, MEADOW)):
                        continue
                    for _ in range(30):
                        u, v = f.players[0]['pos'][0]-x, f.players[0]['pos'][1]-y-7
                        far = dist((u, v), aim) or 1
                        f.act(0, 'axis', [(aim[0]-u)/far, (aim[1]-v)/far])
                        f.tick(.05)
                    belly = -37-35*max(0, 1-((u-8)/46)**2)**.5 if abs(u-8) < 46 else 0
                    head = -26-23*max(0, 1-((u+52)/24)**2)**.5 if abs(u+52) < 24 else 0
                    self.assertLess(v-min(belly, head) if v < 0 else 0, 18, (way, a, b, u, v))
                    # Sitting up it is 118 high, with a head some 30 wide to each side.
                    self.assertFalse(way != 'lullaby' and abs(u) < 26 and -90 < v < 0, (way, a, b, u, v))

    def test_followers_keep_out_of_its_body(self):
        """The creatures that follow walk on the same ground as the trainers (web/world/motion.js)."""
        f = game()
        f.flags.update(road='1', road_method='flute', mead_flour='-5')
        clock(f, 21)
        walls = f.view(0)['trip']['mead']['walls']
        x, y = NAPS['flute']
        code = """
import {ground} from '%s'
import {setCatalog} from '%s'
import fs from 'fs'
const [rows, walls, cells] = JSON.parse(fs.readFileSync(0, 'utf8'))
setCatalog({field: {tile: 24, forms: {}}, partners: []}, null)
const on = walls => cells.map(([u, v]) => ground({map: {rows}}, {obstacles: [], trip: {mead: {walls}}}).walkable(u * 24 + 12, v * 24 + 12))
console.log(JSON.stringify([on(walls), on([])]))
""" % tuple((WEB/name).as_uri() for name in ('world/motion.js', 'world/catalog.js'))
        cells = [(x, y), (x, y-1), (x, y-2), (x, y+1)]
        done = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True,
                              input=json.dumps([MAPS[MEADOW]['rows'], walls, cells]))
        self.assertEqual(0, done.returncode, done.stderr[-1500:])
        self.assertEqual([[False, False, False, True], [True]*4], json.loads(done.stdout))

    def test_its_belly_can_be_jumped_on_from_every_side(self):
        for way in NAPS:
            f = game()
            f.flags.update(road='1', road_method=way, mead_flour='-5')
            clock(f, 21)
            x, y = NAPS[way]
            for dx, dy in ((0, 1), (1, 1), (4, 0), (1, -4), (-1, -4), (2, -3)):
                f.players[0]['pos'] = center(x+dx, y+dy)
                if clear(f.players[0]['pos'], MEADOW, f.walls(0, MEADOW)):
                    spot = next(s for s in f.road_actions(0, MEADOW) if s['id'] == 'mead_belly')
                    self.assertLess(dist(f.players[0]['pos'], center(spot['x'], spot['y'])), spot['reach']-2, (way, dx, dy))

    def test_an_old_save_beside_its_head_comes_free(self):
        for way in NAPS:
            f = game()
            f.flags.update(road='1', road_method=way, mead_flour='-5')
            x, y = NAPS[way]
            for p in f.players:
                p['pos'] = center(x-3, y)
            restart(f)
            for p in f.players:
                self.assertTrue(clear(p['pos'], MEADOW, f.walls(0, MEADOW)), (way, p['pos']))
                self.assertLess(dist(p['pos'], center(x-3, y)), 60, way)

    def test_whoever_stands_where_it_lies_down_steps_aside(self):
        f = game()
        f.flags.update(road='1', road_method='bread', mead_flour='-5')
        m = next(iter(f.local[MEADOW].values()))
        m['pos'] = center(*NAPS['bread'])
        f.folk_of(MAILI)['pos'] = center(*NAPS['bread'])
        f.mead_make_room()
        self.assertNotIn(cell(m['pos']), f.nap_cells())
        self.assertNotIn(cell(f.folk_of(MAILI)['pos']), f.nap_cells())


class OtherWays(unittest.TestCase):
    """Nobody has to guess that there is something else than a battle."""

    def ready(self):
        f = game()
        for seen in f.seen:
            seen['tide'] = '胜利'
        f.grace = [1e9, 1e9]
        f.players[0].update(pos=center(53, 24))
        f.players[1].update(pos=center(52, 25))
        return f

    def test_the_journal_follows_what_they_know(self):
        f, said = self.ready(), []
        self.assertIsNone(f.goal(0).get('note'))
        for step in ('meadow_met', 'mead_news:mead_pu:asleep', 'flute', 'mead_met:mead_pu', 'mead_news:mead_pu:found'):
            f.flags[step] = '1'
            goal = f.goal(0)
            said.append((goal['id'], goal['note']))
        self.assertEqual(['road', 'flute', 'road', 'mead_pu', 'road'], [key for key, _ in said])
        self.assertEqual(5, len({note for _, note in said}))
        f.flags['road'] = '1'
        self.assertIsNone((f.goal(0) or {}).get('note'))

    def test_grandpa_pu_knows_his_flute_before_anybody_met_snorlax(self):
        f = self.ready()
        f.flags.update({'flute': '1', 'mead_met:'+PU: '1'})
        for seen in f.seen:
            seen['told:mead_meet:'+PU] = '1'
        clock(f, 9)
        self.assertEqual(PU, f.goal(0)['id'])
        x, y = f.folk_of(PU)['pos']
        f.players[0]['pos'] = [x-30, y]
        f.act(0, 'site', PU)
        run(f, .3)
        text = f.actions(0)['text']
        self.assertIn('是我刻的', text)
        self.assertNotIn('大家伙', text)
        goal = f.goal(0)
        self.assertEqual('road', goal['id'])
        self.assertNotIn('note', goal)
        f.flags['meadow_met'] = '1'
        self.assertIn('笛子', f.goal(0)['note'])
        self.assertEqual('road', f.goal(0)['id'])
        # He tells what it is good for, without finding out about his flute a second time.
        words = f.folk_rows(0, PU, 'news', f.folk_news(0, PU))[0][1]
        self.assertIn('大家伙', words)
        self.assertNotIn('刻着', words)
        self.assertIn('听它醒', f.goal(0)['note'])

    def test_followers_on_the_ranch_know_of_the_flour_cart(self):
        f = self.ready()
        f.cart_today = lambda: False
        self.assertFalse(f.road_view(0, RANCH))
        f.cart_today = lambda: True
        self.assertEqual(3, len(f.road_view(0, RANCH)['mead']['walls']))

    def test_thinking_of_something_else(self):
        f, said = self.ready(), []
        for _ in range(2):
            f.act(0, 'site', 'road')
            run(f, .3)
            self.assertIn('mead_think', [cmd for cmd, _ in f.actions(0)['buttons']])
            f.act(0, 'resolve', [f.panel[0][1], 'mead_think'])
            run(f, .3)
            said.append(f.actions(0)['text'])
            f.panel[:] = [None, None]
            for words in f.words:
                words.clear()
        self.assertIn('草原上的人', said[0])
        self.assertIn('面包', said[1])
        self.assertNotIn('road', f.flags)
        f.life.bags[0]['bread'] = 1  # now there is another way already
        f.act(0, 'site', 'road')
        run(f, .3)
        self.assertNotIn('mead_think', [cmd for cmd, _ in f.actions(0)['buttons']])

    def test_xiaosui_tells_her_trouble_once(self):
        f = self.ready()
        for seen in f.seen:
            seen['told:mead_trouble'] = '1'
        f.act(0, 'site', 'road')
        run(f, .3)
        text = f.actions(0)['text']
        self.assertIn('就是它', text)
        self.assertNotIn('你们也过不去', text)
        self.assertIn('叫醒它', text)

    def test_the_words_about_the_bread_fit_its_eyes(self):
        for hour, words in ((7, '张大嘴'), (12, '眼睛都没睁')):
            f = self.ready()
            f.flags.update(road='1', road_method='fight', mead_flour='-5')
            clock(f, hour)
            f.life.bags[0]['bread'] = 1
            f.road_snack(0, 'road')
            run(f, .2)
            self.assertIn(words, f.actions(0)['text'])

    def test_who_talks_stands_beside_them_and_both_look_at_each_other(self):
        for key in (MAILI, PU):
            f = self.ready()
            clock(f, 9)
            run(f, .2)
            x, y = f.folk_of(key)['pos']
            f.players[1].update(pos=center(40, 22))
            for side in (30, -30):  # from the south and from the north
                f.stop(0)
                f.players[0]['pos'] = [x, y+side]
                if not clear(f.players[0]['pos'], MEADOW, f.walls(0, MEADOW)):
                    continue
                f.act(0, 'site', key)
                run(f, 1.5)
                u, v = f.players[0]['pos']
                self.assertGreaterEqual(abs(u-x), 18, (key, side))
                self.assertEqual((f.players[0]['face']+4) % 8, f.folk_heed(key), (key, side))

    def test_the_bank_has_no_pocket(self):
        f = self.ready()
        for x in (46, 47):
            self.assertTrue(clear(center(x, 15), MEADOW, f.walls(0, MEADOW)))

    def test_the_empty_nest_is_used_from_its_middle(self):
        f = self.ready()
        for y in (13, 14, 15):
            f.players[0]['pos'] = center(54, y)
            self.assertTrue(f.play_near(0, 'mead_nest'), y)

    def test_one_lies_in_the_hollow_unless_snorlax_does(self):
        # From the edge of the bed (54,15): inside while it is empty, wherever Snorlax sleeps instead.
        for way in (None, *NAPS):
            f = self.ready()
            if way:
                f.flags.update(road='1', road_method=way, mead_flour='-5')
            clock(f, 21)
            for i in (0, 1):
                f.players[i]['pos'] = center(54-i, 15)
                f.act(i, 'interact', {'play': 'mead_nest'})
            run(f, 1.5)  # they walk to the place before it first
            rows = {f.rest_view(i, MEADOW)[1] for i in (0, 1)}
            self.assertEqual({374 if way == 'flute' else 318}, rows, way)


if __name__ == '__main__':
    unittest.main()
