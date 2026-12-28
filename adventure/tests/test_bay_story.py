"""Shipwreck bay, "The burning village": every step of the story, the beam, two trainers apart,
loading and old saves.
"""
import itertools
import json
import subprocess
import tempfile
import unittest
from math import dist
from pathlib import Path

from field.both import WAIT
from field.together import AWAY
from rooms import saves
from rooms.room import Room
from stories import bay, bay_data
from stories.bay_data import (
    ASK, AUNT, BAY, BELL, BOX, CARP, DOWN, EAST, FAREWELL, FIRE, GYARADOS, HOLD, HOME,
    HOMECOMING, HOUSES, INTRO, JOINED, LANES, MAST, PARTING, RAINED, SITES, TUGS, WEST, WON,
)
from stories.bay_scenes import off_lane
from test_story_order import PARTS, hear
from world.places import SPOTS
from world.regions import GATES, MAPS, PASSABLE, TILE, TOWN, VILLAGE_PIER, center, clear, route


class BayStoryTest(unittest.TestCase):
    solo = False

    def setUp(self):
        folder = self.enterContext(tempfile.TemporaryDirectory())
        self.room = Room()
        self.room.path = Path(folder)/'ABCDEFGH.gz'
        self.room.tokens = ['one', 'two']
        self.start(self.solo)

    def start(self, solo):
        game = self.room.game
        game.solo = solo
        game.open_picker()
        game.choose(0, [0])
        if not solo:
            game.choose(1, [1])
        self.f = game.field
        for i in range(2):
            self.f.panel[i] = None
        return self.f

    # ---- helpers ----
    def put(self, i, *at, z=BAY):
        self.f.players[i].update(region=z, pos=center(*at))
        self.f.stop(i)

    def run_for(self, seconds, dt=.05):
        for _ in range(round(seconds/dt)):
            self.f.tick(dt)

    def at(self, i, key):
        self.f.players[i]['region'] = SPOTS[key]['z']
        s = self.f.nearest(i, key)
        self.assertIsNotNone(s, key)
        self.put(i, s['x'], s['y'], z=s['z'])

    def open(self, i, key):
        self.at(i, key)
        self.f.act(i, 'site', key)
        return self.f.actions(i) if self.f.panel[i] else None

    def choose(self, i, cmd):
        self.f.act(i, 'resolve', [self.f.actions(i)['ticket'], cmd])

    def lines(self, i):
        return [row['text'] for row in self.f.actions(i)['dialogue']]

    def enter(self, *seats):
        """Walk to the village entrance, watch the arrival scene, and close both talks."""
        for i in seats or (0,):
            self.put(i, 41, 31)
        self.run_for(bay_data.SCENES['intro']+.2)
        for i in seats or (0,):
            self.assertEqual(INTRO, self.f.panel[i][0])
            self.f.act(i, 'dismiss', None)
        self.run_for(bay_data.SCENES['guard']+.4)
        for i in seats or (0,):
            self.assertEqual(ASK, self.f.panel[i][0])
            self.f.act(i, 'dismiss', None)

    def beat(self, i, key, outcome='A'):
        self.open(i, key)
        self.choose(i, 'fight')
        self.assertTrue(self.f.fights[i], key)
        self.f.finish_trial(self.f.fights[i], outcome)

    def rescue(self, i, key):
        self.beat(i, key)
        self.f.close_result(i)
        self.assertEqual(key, self.f.panel[i][0])
        self.f.act(i, 'dismiss', None)
        self.untie(i, key)

    def untie(self, i, key):
        for _ in range(TUGS):
            self.at(i, key)
            self.f.act(i, 'site', key)
            self.run_for(.4)
        self.assertIn(key, self.f.flags)

    def calm(self, i=0):
        for key in SITES:
            if key not in self.f.flags:
                self.rescue(i, key)
        self.beat(i, GYARADOS)
        self.f.close_result(i)

    def finish(self, i=0, answer='later'):
        """Go on from the win to the farewell."""
        seats = self.f.bay_here()
        for page, scene in ((DOWN, 'rain'), (RAINED, 'plank'), (PARTING, 'part')):
            self.run_for(.2)
            for n in seats:
                self.assertEqual(page, self.f.panel[n][0])
                self.f.act(n, 'dismiss', None)
            self.run_for(.1)
            self.assertEqual(scene, self.f.bay_scene['kind'])
            self.run_for(bay_data.SCENES[scene])
        self.run_for(.2)
        self.assertEqual(FAREWELL, self.f.panel[i][0])
        self.choose(i, answer)

    def restore(self):
        saves.checkpoint(self.room)
        room = Room()
        room.path = self.room.path
        self.assertTrue(saves.restore(room, 'one'))
        self.room, self.f = room, room.game.field
        return self.f


class StoryTest(BayStoryTest):
    def test_first_visit_plays_the_scene_then_asks_for_help(self):
        f = self.f
        self.put(0, 36, 30)
        self.run_for(.2)
        self.assertIsNone(f.bay_scene)
        self.assertEqual('whole', f.bay_state(0))
        self.put(0, 41, 31)
        f.tick(.05)
        self.assertEqual('intro', f.bay_scene['kind'])
        f.act(0, 'axis', [1, 0])
        before = list(f.players[0]['pos'])
        self.run_for(1)
        self.assertEqual(before, f.players[0]['pos'])
        self.run_for(bay_data.SCENES['intro']-.8)
        self.assertEqual('collapsed', f.bay_state(0))
        self.assertEqual(INTRO, f.panel[0][0])
        f.act(0, 'dismiss', None)
        self.run_for(.2)
        self.assertEqual(('guard', 'pier'), (f.bay_scene['kind'], f.bay_beam['lane']))
        self.run_for(bay_data.SCENES['guard']+.2)
        self.assertEqual(ASK, f.panel[0][0])
        f.act(0, 'dismiss', None)
        self.assertEqual(AUNT, f.goal(0)['id'])
        self.assertTrue(f.nearest(0, AUNT)['call'])

    def test_no_beat_is_longer_than_three_lines(self):
        pages = [v for k, v in vars(bay).items() if k.endswith(('_LINES', '_MORE', '_STRANGER'))]
        for page in pages:
            for rows in page.values() if isinstance(page, dict) else [page]:
                if not isinstance(rows, str):
                    self.assertLessEqual(len(rows), 3, rows)

    def test_aunt_explains_and_offers_more(self):
        self.enter()
        point = self.open(0, AUNT)
        self.assertIn('昨天来了一伙穿黑衣服的人', point['text'])
        self.assertIn(['more', '再聊聊'], point['buttons'])
        self.choose(0, 'more')
        self.assertIn('从来没有。它在这湾里住了好多年', self.f.actions(0)['text'])
        self.f.act(0, 'dismiss', None)
        self.assertEqual(WEST, self.f.goal(0)['id'])
        self.assertIn('西滩、断桅下、东岸', self.open(0, AUNT)['text'])

    def test_sites_work_in_any_order_without_asking_first(self):
        self.enter()
        for n, key in enumerate((EAST, WEST, MAST), 1):
            self.rescue(0, key)
            self.assertEqual(n, self.f.bay_rescued())
        self.assertEqual(GYARADOS, self.f.goal(0)['id'])
        self.assertEqual(6, self.f.stats[0]['rescues'])

    def test_the_rescues_can_be_shared_out_in_any_order(self):
        for order in itertools.permutations(SITES):
            for seats in ((0, 1, 0), (0, 1, 1), (0, 0, 1)):
                with self.subTest(order=order, seats=seats):
                    self.start(False)
                    self.enter(0, 1)
                    for n, (seat, key) in enumerate(zip(seats, order), 1):
                        self.rescue(seat, key)
                        self.assertEqual(n, self.f.bay_rescued())
                    self.assertEqual([GYARADOS]*2, [self.f.goal(i)['id'] for i in (0, 1)])

    def test_two_rescues_side_by_side(self):
        """Battles take turns, as everywhere in the game. Freeing the Magikarp does not."""
        for one, two in itertools.permutations(SITES, 2):
            with self.subTest(one=one, two=two):
                self.start(False)
                f = self.f
                self.enter(0, 1)
                self.open(0, one)
                self.choose(0, 'fight')
                self.open(1, two)
                self.assertEqual('help_friend', f.panel[1][0])
                f.act(1, 'dismiss', None)
                f.finish_trial(f.fights[0], 'A')
                f.close_result(0)
                self.beat(1, two)
                f.close_result(1)
                for _ in range(8):
                    for i in (0, 1):
                        if f.panel[i]:
                            f.act(i, 'dismiss', None)
                    self.run_for(.3)
                for _ in range(TUGS):
                    for i, key in enumerate((one, two)):
                        self.at(i, key)
                        f.act(i, 'site', key)
                    self.run_for(.4)
                self.assertEqual(['free']*2, [f.bay_site(k)['state'] for k in (one, two)])
                self.assertEqual(2, f.bay_rescued())

    def test_grunt_talks_then_walks_off(self):
        self.enter()
        self.beat(0, WEST)
        self.assertEqual(-1, self.f.bay_site(WEST)['leave'])
        self.f.close_result(0)
        self.run_for(1)
        self.assertEqual(-1, self.f.bay_site(WEST)['leave'])
        self.f.act(0, 'dismiss', None)
        self.f.tick(.05)
        self.assertGreater(self.f.bay_site(WEST)['leave'], 0)
        self.assertEqual('held', self.f.bay_site(WEST)['state'])
        self.assertNotIn(WEST, self.f.flags)

    def test_untying_takes_several_pulls_and_both_players_can_help(self):
        f = self.f
        self.enter(0, 1)
        self.beat(0, WEST)
        f.close_result(0)
        f.act(0, 'dismiss', None)
        for n, seat in enumerate((0, 1, 0), 1):
            self.at(seat, WEST)
            f.act(seat, 'site', WEST)
            self.assertIsNone(f.panel[seat])
            self.assertEqual(n, f.bay_site(WEST)['work'][0])
            self.run_for(.4)
        self.assertEqual('free', f.bay_site(WEST)['state'])
        self.assertIsNone(f.nearest(0, WEST))

    def test_losing_keeps_everything_and_allows_another_try(self):
        self.enter()
        self.beat(0, WEST, 'B')
        self.f.close_result(0)
        self.assertNotIn(WEST+WON, self.f.flags)
        self.f.act(0, 'dismiss', None)
        for key in SITES:
            self.rescue(0, key)
        self.beat(0, GYARADOS, 'B')
        self.f.close_result(0)
        self.assertNotIn(GYARADOS, self.f.flags)
        self.assertEqual(3, self.f.bay_rescued())
        self.assertIn('再来一次', self.open(0, GYARADOS)['text'])

    def test_calming_brings_rain_then_goodbye(self):
        f = self.f
        self.enter()
        self.calm()
        self.assertEqual('rain', f.bay_phase())
        self.assertEqual('collapsed', f.bay_state(0))
        self.finish()
        self.assertEqual('calm', f.bay_phase())
        self.assertEqual(['out']*5, f.bay_target())
        self.assertTrue(f.open_track('bay'))
        panel = self.open(0, GYARADOS)
        self.assertEqual([], panel['buttons'])

    def test_rain_only_falls_in_the_bay(self):
        f = self.f
        self.enter()
        self.calm()
        self.run_for(.2)
        f.act(0, 'dismiss', None)
        self.run_for(.1)
        self.assertIsNone(f.bay_sky(BAY))
        self.run_for(bay_data.RAIN_FALL+.2)
        self.assertEqual('阵雨', f.trip_view(0)['sky'])
        self.assertIsNone(f.bay_sky(TOWN))

    def test_the_carp_joins_both_once(self):
        f = self.f
        self.enter(0, 1)
        self.calm()
        self.finish(0, 'join')
        self.assertEqual([1, 1], [sum(m.get('bond') == CARP for m in b) for b in f.books])
        f.panel[1] = None
        self.run_for(.2)
        f.panel[1] = None
        self.assertIsNone(self.open(1, CARP))  # already invited by someone: feed the fish directly
        self.assertEqual([1, 1], [sum(m.get('bond') == CARP for m in b) for b in f.books])
        self.assertIsNotNone(f.bay_view(1, BAY)['bay']['feed'])
        self.assertIn(bay_data.FED, f.flags)

    def test_carp_waits_after_later(self):
        f = self.f
        self.enter()
        self.calm()
        self.finish()
        panel = self.open(0, CARP)
        self.assertEqual(['join', 'feed', 'later'], [c for c, _ in panel['buttons']])
        self.choose(0, 'join')
        self.assertTrue(f.shared_story_claimed(CARP))
        self.assertTrue(f.bonded(0, len(f.books[0])-1))

    def test_one_feeds_the_carp_while_the_friend_invites_it(self):
        """Each has a page of their own open; both answers count, whoever is first."""
        for order in (('join', 'feed'), ('feed', 'join')):
            with self.subTest(order=order):
                self.setUp()
                f = self.f
                self.enter(0, 1)
                self.calm()
                self.finish()
                self.run_for(.2)
                f.panel[:], f.listen[:] = [None, None], [None, None]
                f.flags.pop(bay_data.FED, None)
                f.bay_feed = None
                for i in (0, 1):
                    self.at(i, CARP)
                    f.panel[i] = (CARP, 900+i)
                for i, cmd in enumerate(order):
                    f.act(i, 'resolve', [900+i, cmd])
                self.assertTrue(f.shared_story_claimed(CARP), order)
                self.assertIn(bay_data.FED, f.flags, order)
                self.assertIsNotNone(f.bay_feed, order)

    def test_carp_can_be_reached_from_the_shore_and_the_pier(self):
        """It can be used wherever it is drawn: in reach from the shore and the pier, and choosing
        it walks there.
        """
        import re
        x, y = map(float, re.search(r'const WAIT = \[([\d.]+), ([\d.]+)\]', (Path(bay.__file__).parents[2]/'web/bay.js').read_text(encoding='utf-8')).groups())
        self.assertLess(dist((x*TILE, y*TILE), center(*bay_data.WAIT_AT)), 6)
        f = self.f
        self.enter()
        self.calm()
        self.finish()
        for at in ((45, 36), (46, 36), (47, 36), (47, 37), (47, 38), (47, 39)):
            with self.subTest(at=at):
                f.panel[0] = None
                self.put(0, *at)
                f.act(0, 'site', CARP)
                self.assertEqual(CARP, (f.panel[0] or [None])[0])
        f.panel[0] = None
        self.put(0, 46, 33)
        f.act(0, 'site', CARP)
        self.assertIsNone(f.panel[0])
        self.run_for(4)
        self.assertEqual(CARP, (f.panel[0] or [None])[0])
        self.choose(0, 'join')  # the choices have to work from this distance too
        self.assertTrue(f.shared_story_claimed(CARP))

    def test_dismissing_the_farewell_counts_as_later(self):
        self.enter()
        self.calm()
        for scene in ('rain', 'plank', 'part'):
            self.run_for(.2)
            self.f.act(0, 'dismiss', None)
            self.run_for(bay_data.SCENES[scene]+.2)
        self.f.act(0, 'dismiss', None)
        self.assertIn(bay_data.BYE, self.f.flags)
        self.assertFalse(self.f.shared_story_claimed(CARP))

    def test_houses_are_repaired_over_days(self):
        f = self.f
        self.enter()
        self.calm()
        self.finish()
        for steps, want in ((1, ['tent', 'out', 'out', 'tent', 'tent']), (2, ['frame', 'tent', 'tent', 'frame', 'frame']),
                            (3, ['mend', 'frame', 'frame', 'mend', 'mend']), (4, ['fixed', 'mend', 'mend', 'fixed', 'fixed']),
                            (5, ['fixed']*5)):
            f.flags[bay_data.BUILT] = str(steps)
            self.assertEqual(want, f.bay_target())
            self.assertEqual({'state': 'gone'}, f.bay_site(WEST))

    def test_villagers_and_gyarados_remember_a_return_visit(self):
        f = self.f
        self.enter()
        self.calm()
        self.finish()
        self.assertFalse(f.bay_back(0))
        # the friend stays in the bay: houses and Gyarados look as before, but it knows you
        self.put(1, 30, 30)
        self.put(0, 32, 30, z=TOWN)
        self.run_for(.1)
        self.put(0, 41, 31)
        self.run_for(.1)
        self.assertTrue(f.bay_view(0, BAY)['bay']['back'])
        self.assertIn('你们回来啦', self.open(0, AUNT)['text'])

    def test_calm_gyarados_is_no_longer_offered_as_a_boss(self):
        f = self.f
        self.enter()
        self.calm()
        self.finish()
        self.at(0, GYARADOS)
        point = next(p for p in f.view(0)['trip']['spots'] if p['id'] == GYARADOS)
        self.assertEqual(('story', '摸摸', '暴鲤龙'), (point['kind'], point['verb'], point['label']))
        self.assertNotIn('difficulty', point)

    def test_sendoff_plays_once_when_leaving(self):
        f = self.f
        self.enter()
        self.calm()
        self.finish()
        self.put(0, 34, 28)
        f.tick(.05)
        self.assertEqual('sendoff', f.bay_scene['kind'])
        self.run_for(bay_data.SCENES['sendoff']+.1)
        self.assertIsNone(f.bay_scene)
        self.run_for(.2)
        self.assertIsNone(f.bay_scene)

    def test_water_partner_puts_out_the_small_fire(self):
        f = self.f
        self.enter()
        f.players[0]['lead'] = 'bulbasaur'
        self.assertIn('水系的伙伴', self.open(0, FIRE)['text'])
        f.act(0, 'dismiss', None)
        p = f.players[0]
        f.books[0][p['slot']]['form'] = p['lead'] = 'squirtle'
        f.grace = [f.now+1e6]*2
        self.put(0, 45, 32)
        f.act(0, 'site', FIRE)
        self.run_for(20)
        self.assertIn(bay_data.DOUSED, f.flags)
        self.assertIsNone(f.nearest(0, FIRE))

    def test_cards_come_from_flags(self):
        for key, card in bay_data.CARDS.items():
            self.assertLessEqual({'name', 'look', 'zone', 'line', 'moments'}, set(card), key)
            for row in card['moments']:
                self.assertIn(len(row), (2, 3))


class CoopTest(BayStoryTest):
    def test_a_friend_who_is_away_says_nothing(self):
        names = [p.update(name=n) or n for p, n in zip(self.f.players, ('小岚', '小青'))]
        speakers = lambda point: {row['speaker'] for row in point['dialogue']} & set(names)
        far, near = (25, 12), (42, 32)
        for place, offline, key, said in (
                (near, False, AUNT, {'小青'}), (far, False, AUNT, {'小岚'}), (near, True, AUNT, {'小岚'}),
                (far, False, INTRO, {'小岚', '小青'}), (far, True, INTRO, {'小岚'})):
            with self.subTest(key, place=place, offline=offline):
                f = self.f
                f.bay_mode[0], f.offline[1] = 'first', offline
                self.put(0, 42, 31)
                self.put(1, *place)
                f.ticket += 1
                f.panel[0] = (key, f.ticket)
                self.assertEqual(said, speakers(f.bay_panel(0, key, f.ticket)))
                self.put(1, *(near if place == far else far))
                f.offline[1] = not offline
                self.assertEqual(said, speakers(f.bay_panel(0, key, f.ticket)))  # not while they read

    def test_grunts_are_fought_one_battle_at_a_time(self):
        f = self.f
        self.enter(0, 1)
        self.open(0, WEST)
        self.choose(0, 'fight')
        f.act(1, 'site', MAST)
        self.assertEqual('help_friend', f.panel[1][0])
        f.act(1, 'dismiss', None)
        f.finish_trial(f.fights[0], 'A')
        f.close_result(0)
        f.tick(.05)
        self.open(1, MAST)
        self.choose(1, 'fight')
        f.finish_trial(f.fights[1], 'A')
        f.close_result(1)
        self.assertEqual(WEST, f.panel[0][0])
        f.act(0, 'dismiss', None)  # then both hear the next one
        f.tick(.05)
        self.assertEqual([MAST, MAST], [p[0] for p in f.panel])

    def test_after_a_lost_battle_the_talk_before_it_is_short(self):
        f = self.f
        self.enter(0, 1)
        for key in SITES:
            self.open(0, key)
            told = self.lines(0)
            self.assertGreater(len(told), 1, key)
            self.choose(0, 'fight')
            f.finish_trial(f.fights[0], 'B')
            for i in (0, 1):
                if f.results[i]:
                    f.close_result(i)
            self.run_for(.5)
            for _ in range(4):
                for i in (0, 1):
                    if f.panel[i]:
                        f.act(i, 'dismiss', None)
                self.run_for(.2)
            self.open(0, key)
            self.assertEqual(1, len(self.lines(0)), key)
            self.assertNotIn(self.lines(0)[0], told)
            self.assertIn('fight', [cmd for cmd, _ in f.actions(0)['buttons']])
            f.act(0, 'dismiss', None)
            self.run_for(.2)

    def test_one_site_only_holds_one_fight(self):
        f = self.f
        self.enter(0, 1)
        self.open(0, WEST)
        self.choose(0, 'fight')
        self.assertEqual([], self.open(1, WEST)['buttons'])

    def test_a_partner_who_is_away_does_not_block_the_ending(self):
        self.enter(0, 1)
        self.put(1, 32, 30, z=TOWN)
        self.calm()
        self.finish()
        self.assertIn(bay_data.BYE, self.f.flags)

    def test_an_idle_partner_only_holds_the_rain_for_a_while(self):
        f = self.f
        self.enter(0, 1)
        self.calm()
        self.run_for(.2)
        f.act(0, 'dismiss', None)
        self.run_for(1)
        self.assertIsNone(f.bay_scene)
        self.run_for(WAIT)
        self.assertEqual('rain', f.bay_scene['kind'])


class AsleepTest(BayStoryTest):
    """Seat 1 has put the controller down; seat 0 goes on and closes every page a second after it opens."""

    def awake_alone(self, seconds, done=lambda: False):
        f, seen, end = self.f, [], self.f.now+seconds
        while f.now < end and not done():
            f.pressed_at[0] = f.now
            self.run_for(1)
            if f.bay_scene:
                seen.append(f.bay_scene['kind'])
            if f.panel[0]:
                seen.append(f.panel[0][0])
                f.act(0, 'dismiss', None)
        return list(dict.fromkeys(seen))

    def test_the_fire_goes_on_over_the_first_page_of_a_sleeper(self):
        for i in (0, 1):
            self.put(i, 41+i, 31)
        self.run_for(bay_data.SCENES['intro']+.2)
        self.assertEqual([INTRO]*2, [p[0] for p in self.f.panel])
        self.f.act(0, 'dismiss', None)
        self.assertEqual([], self.awake_alone(AWAY-15))
        self.assertEqual(['guard', ASK], self.awake_alone(40))
        self.assertTrue(self.f.bay_beam)
        self.assertEqual(INTRO, self.f.panel[1][0])  # theirs stays open

    def test_the_beaten_man_walks_off_beside_a_sleeper(self):
        for held in ('panel', 'results'):
            with self.subTest(held):
                f = self.f
                f.bay_leave, f.panel[1], f.results[1] = {WEST: None}, None, None
                if held == 'panel':
                    f.panel[1] = (WEST, 1)
                else:
                    f.results[1] = dict(bayStory=WEST)
                f.pressed_at = [f.now, f.now]
                f.tick_bay()
                self.assertIsNone(f.bay_leave[WEST])
                f.pressed_at[1] = f.now-AWAY-1
                f.tick_bay()
                self.assertIsNotNone(f.bay_leave[WEST])

    def test_the_farewell_waits_no_longer_than_the_rule(self):
        f = self.f
        self.enter(0, 1)
        self.calm()
        self.run_for(.2)
        self.assertEqual([DOWN]*2, [p[0] for p in f.panel])
        begun = f.pressed_at[1] = f.now
        seen = self.awake_alone(200, lambda: bay_data.BYE in f.flags)
        self.assertEqual(FAREWELL, seen[-1])
        self.assertLess(f.now-begun, AWAY+sum(bay_data.SCENES[k] for k in ('rain', 'plank', 'part'))+5)

    def test_the_goal_is_the_farewell_until_it_is_over(self):
        f = self.f
        self.enter(0, 1)
        self.calm()
        f.flags[bay_data.PHOTO] = '1'  # they were in the hold already
        for _ in range(3):
            self.assertEqual([GYARADOS]*2, [f.goal(i)['id'] for i in (0, 1)])
            self.assertIsNotNone(f.goal_way(0))
            self.run_for(1)
        self.put(0, *next((x, y) for y, row in enumerate(MAPS[HOLD]['rows']) for x, c in enumerate(row) if c in PASSABLE), z=HOLD)
        self.assertEqual(GYARADOS, f.goal(0)['id'])
        del f.flags[bay_data.PHOTO]
        f.flags[bay_data.BYE] = '1'
        self.assertEqual(BOX, f.goal(0)['id'])


class BeamTest(BayStoryTest):
    def test_lanes_end_on_houses_and_spare_villagers(self):
        houses = {n: (x, y) for n, (x, y, kind) in enumerate(b for b in MAPS[BAY]['buildings'] if b[2] == 'bay_hut')}
        for name, lane in LANES.items():
            if lane['house'] is not None:
                x, y = houses[lane['house']]
                self.assertTrue(abs(lane['b'][0]-x) <= 2.5 and y-2.5 <= lane['b'][1] <= y+.5, name)
            for key in (*bay_data.VILLAGERS, FIRE, *SITES):
                s = SPOTS[key]
                gap = off_lane(center(s['x'], s['y']), center(*lane['a']), center(*lane['b']))
                self.assertGreaterEqual(gap, 1.5*TILE, (name, key))

    def test_beam_pushes_to_a_free_cell_and_never_hurts(self):
        f = self.f
        self.enter()
        for name, lane in LANES.items():
            for t in (0, .3, .6, .9):
                pos = [(a+(b-a)*t)*TILE+12 for a, b in zip(lane['a'], lane['b'])]
                if not clear(pos, BAY, f.walls(0, BAY)):
                    continue
                f.bay_beam_start(name)
                f.players[0]['pos'] = pos
                dest = f.bay_escape(0)
                self.assertIsNotNone(dest, (name, t))
                self.assertTrue(clear(dest, BAY, f.walls(0, BAY)))
                self.assertTrue(route(dest, center(32, 22), BAY, travel=True, blocked=f.walls(0, BAY)))

    def test_a_hit_glides_the_player_away(self):
        f = self.f
        self.enter()
        f.bay_beam_start('house1')
        x, y = LANES['house1']['a']
        f.players[0]['pos'] = [x*TILE+12, y*TILE+12]
        book = [dict(m) for m in f.books[0]]
        self.run_for(bay_data.CHARGE+.1)
        self.assertIsNotNone(f.bay_hit[0])
        f.act(0, 'axis', [1, 0])
        self.run_for(1)
        self.assertIsNone(f.bay_push[0])
        self.assertGreater(dist(f.players[0]['pos'], [x*TILE+12, y*TILE+12]), 24)
        self.assertEqual(book, f.books[0])

    def test_pier_is_guarded_until_all_are_free(self):
        f = self.f
        self.enter()
        pier = [(x, y) for x, y in VILLAGE_PIER if y > 36]
        self.assertTrue(set(pier) <= f.walls(0, BAY))
        self.put(0, 47, 36)
        self.run_for(8)
        self.assertEqual('pier', f.bay_beam['lane'])
        for key in SITES:
            f.panel[0] = None
            self.rescue(0, key)
        self.assertFalse(set(pier) & f.walls(0, BAY))
        self.run_for(.1)
        self.assertIsNone(f.bay_beam)

    def test_both_players_see_the_same_beam(self):
        self.enter(0, 1)
        self.run_for(1)
        self.assertEqual(self.f.bay_view(0, BAY)['bay']['beam'], self.f.bay_view(1, BAY)['bay']['beam'])


class PartnerTest(BayStoryTest):
    """"It wants to see the world too": on returning, Gyarados waits by the pier and is ready to
    come along.
    """
    def settle(self, answer='later'):
        self.enter(0, 1)
        self.calm()
        self.finish(answer=answer)
        for i in range(2):
            if self.f.panel[i]:
                self.f.act(i, 'dismiss', None)
        self.run_for(.2)

    def travel(self, *seats, home=True):
        for i in seats:
            self.put(i, 32, 30, z=TOWN)
        self.run_for(.1)
        if home:
            for i in seats:
                self.put(i, 44, 31)
            self.run_for(.1)

    def back(self):
        self.settle()
        self.travel(0, 1)
        self.run_for(bay_data.SCENES['home']+.2)

    def mine(self, i):
        return [m for m in self.f.books[i] if m.get('bond') == GYARADOS]

    def test_it_waits_only_after_a_trip_to_another_map(self):
        f = self.f
        self.settle()
        self.assertEqual([], self.open(0, GYARADOS)['buttons'])
        f.act(0, 'dismiss', None)
        for i in range(2):  # going down to the hold does not count as leaving
            self.put(i, 5, 5, z=HOLD)
        self.run_for(.1)
        self.put(0, 44, 31)
        self.run_for(.1)
        self.assertNotIn(HOME, f.flags)
        self.assertFalse(f.bay_back(0))
        self.travel(0, 1)
        self.assertIn(HOME, f.flags)
        self.assertEqual({'out'}, {f.bay_state(n) for n in range(5)})  # so soon nothing is mended
        self.assertEqual(('home', [0, 1]), (f.bay_scene['kind'], f.bay_scene['seats']))
        self.run_for(bay_data.SCENES['home']+.2)
        for i in range(2):
            self.assertEqual(HOMECOMING, f.panel[i][0])
            self.assertEqual(['join', 'later'], [b[0] for b in f.actions(i)['buttons']])

    def test_nothing_changes_while_someone_stays_in_the_bay(self):
        self.settle()
        self.travel(0)
        self.assertNotIn(HOME, self.f.flags)

    def test_joining_gives_the_partner_to_both(self):
        f = self.f
        self.back()
        fights = f.fights[:]
        self.choose(1, 'join')
        self.assertEqual([None, None], f.panel)  # one yes counts for both, and nobody reads it again
        self.assertEqual((1, 1), (len(self.mine(0)), len(self.mine(1))))
        self.assertEqual(fights, f.fights)
        mon = self.mine(1)[0]
        self.assertEqual(('gyarados', 'magikarp'), (mon['form'], mon['key']))
        self.assertEqual(min(SPOTS[GYARADOS]['level'], f.level_cap(1)), mon['level'])
        self.assertIn(JOINED, f.flags)
        self.assertEqual([None, None], f.gains)  # first watch it swim over, then show "received"
        self.run_for(bay_data.LEAVE+.1)
        self.assertEqual(['gyarados']*2, [g[2] for g in f.gains])
        self.assertTrue(f.bay_view(0, BAY)['bay']['gone'])
        self.assertIsNone(f.nearest(0, GYARADOS))
        self.assertIsNotNone(f.nearest(0, CARP))  # the smallest one is still waiting
        self.assertEqual('bond', f.bonded(1, f.books[1].index(mon)))

    def test_later_keeps_the_offer_open(self):
        f = self.f
        self.back()
        for i in range(2):
            self.choose(i, 'later')
        f = self.restore()
        self.travel(0)
        self.assertIsNone(f.bay_scene)
        self.assertEqual(['join', 'later'], [b[0] for b in self.open(0, GYARADOS)['buttons']])
        self.choose(0, 'join')
        self.assertEqual(1, len(self.mine(0)))

    def test_joins_whether_or_not_the_carp_did(self):
        self.settle('join')
        self.travel(0, 1)
        self.run_for(bay_data.SCENES['home']+.2)
        self.choose(0, 'join')
        self.assertEqual({GYARADOS, CARP}, {m['bond'] for m in self.f.books[0] if m.get('bond')})

    def test_villagers_miss_it_and_it_stays_gone_after_reload(self):
        self.back()
        self.choose(0, 'join')
        f = self.restore()
        self.travel(0)
        self.run_for(1)
        self.assertIsNone(f.bay_scene)
        self.assertIsNone(f.nearest(0, GYARADOS))
        self.assertEqual([1, 1], [len(self.mine(i)) for i in (0, 1)])
        self.assertIn('它在外头', self.open(0, AUNT)['text'])

    def test_old_save_without_it_gets_the_offer(self):
        f = self.f
        f.flags[GYARADOS] = '旧剧情'
        self.put(0, 44, 31)
        self.run_for(bay_data.SCENES['home']+.4)
        self.assertEqual(HOMECOMING, f.panel[0][0])
        self.choose(0, 'join')
        self.assertEqual(1, len(self.mine(0)))

    def test_old_save_that_caught_it_gets_no_second_one(self):
        f = self.f
        f.flags[GYARADOS] = '旧剧情'
        f.seen[1]['caught:'+GYARADOS] = True
        self.travel(0, 1)
        self.run_for(1)
        self.assertNotIn(HOME, f.flags)
        self.assertIsNone(f.bay_scene)
        f.bay_ride_along(0)
        self.assertEqual([], self.mine(0))


class HoldTest(BayStoryTest):
    def test_guard_leaves_after_the_rescues(self):
        f = self.f
        door = next(g for g in GATES[BAY] if g['to'] == HOLD)
        self.put(0, door['x'], door['y'])
        f.cross(0, door)
        self.assertEqual(BAY, f.players[0]['region'])
        for key in SITES:
            f.flags[key] = 'x'
        f.cross(0, door)
        self.assertEqual(HOLD, f.players[0]['region'])

    def test_photo_goes_to_the_lighthouse(self):
        f = self.f
        for key in SITES:
            f.flags[key] = 'x'
        self.assertIn('有人不想让它响', self.open(0, BELL)['text'])
        self.assertIn(['lift', '掀开毯子'], self.open(0, BOX)['buttons'])
        self.choose(0, 'lift')
        self.assertIn('他们往北去了', f.actions(0)['text'])
        for i in range(2):
            self.assertIsNotNone(f.keepsake(i, 'bay_photo'))
        self.run_for(.2)
        self.assertIn('纪念册', f.actions(1)['text'])  # the friend is told as well
        f.panel[:], f.words[:] = [None, None], [[], []]
        for active in (True, False):
            f.tide_story['active'] = active
            self.put(0, 30, 34, z=TOWN)
            # in the old journey it only appears from afternoon to dusk
            if f.nearest(0, 'lamplight'):
                self.assertIn('give_photo', [c for c, _ in self.open(0, 'lamplight')['buttons']])
                f.panel[0] = None
        f.tide_story['active'] = True
        self.open(0, 'lamplight')
        self.choose(0, 'give_photo')
        self.assertEqual(bay_data.LAMP, f.panel[0][0])
        self.assertTrue(f.bay_view(0, TOWN)['lampNorth'])

    def test_both_may_choose_to_show_the_photo(self):
        """Both read the same page: the answer of the second one leads to the same next page, too."""
        f = self.f
        f.flags[bay_data.PHOTO] = 'x'
        f.tide_story['active'] = True
        for i in range(2):
            self.put(i, 21+i, 38, z=TOWN)
            self.assertEqual('lamplight', f.nearest(i, 'lamplight') and 'lamplight')
            f.panel[i] = ('lamplight', 900+i)
            self.assertIn('give_photo', [c for c, _ in f.actions(i)['buttons']])
        for i in range(2):
            f.act(i, 'resolve', [900+i, 'give_photo'])
        self.run_for(1)
        self.assertEqual([bay_data.LAMP]*2, [p and p[0] for p in f.panel])

    def find_photo(self, *seats):
        f = self.f
        for key in SITES:
            f.flags[key] = 'x'
        f.flags[GYARADOS] = 'x'
        for i in seats:
            self.at(i, BOX)
        self.open(0, BOX)
        self.choose(0, 'lift')
        return f

    def test_the_way_north_is_said_once_after_the_photo(self):
        f = self.find_photo(0)
        self.run_for(1)
        self.assertEqual(BOX, f.panel[0][0])  # not while the photo is still being read
        f.act(0, 'dismiss', None)
        self.run_for(.2)
        self.assertEqual(bay_data.NORTH, f.panel[0][0])
        self.assertEqual([text for _, text in bay_data.NORTH_LINES], self.lines(0))
        for _ in range(20):  # the news of the open road may follow, these words do not come again
            f.act(0, 'dismiss', None)
            self.run_for(.1)
            self.assertNotEqual(bay_data.NORTH, (f.panel[0] or [None])[0])

    def test_a_save_with_the_photo_hears_nothing_new(self):
        f = self.f
        f.flags.update({GYARADOS: 'x', bay_data.PHOTO: 'x'})
        self.at(0, BOX)
        self.run_for(1)
        self.assertIsNone(f.panel[0])

    def test_the_way_north_comes_back_after_a_restart(self):
        self.find_photo(0)
        f = self.restore()
        f.panel = [None, None]
        self.put(0, SPOTS[BELL]['x'], SPOTS[BELL]['y']+1, z=HOLD)
        self.run_for(.2)
        self.assertEqual(bay_data.NORTH, f.panel[0][0])

    def test_shared_photo_flag_is_mentioned(self):
        f = self.f
        f.flags['tide_photo'] = 'x'
        f.bay_keep_photo()
        self.assertIn('合照', f.keepsake(0, 'bay_photo')['text'])

    def test_group_photo_taken_later_joins_the_same_page(self):
        f = self.f
        f.flags['bay_photo'] = 'x'
        f.bay_keep_photo()
        self.assertNotIn('合照', f.keepsake(0, 'bay_photo')['text'])
        f.take_photo(0)
        for i in range(2):
            self.assertIn('合照', f.keepsake(i, 'bay_photo')['text'])
        self.assertTrue(f.trip_view(0)['bayPhoto'])


class SoundTest(unittest.TestCase):
    """On one screen two pages receive the same scene, and it must be heard once."""

    def heard(self, couch, seat, friend_here=True):
        script = """
          const url='file://'+process.argv[1]+'/'
          globalThis.document={documentElement:{hasAttribute:()=>false,lang:'zh',dataset:{}},createElement:()=>({getContext:()=>null,style:{}}),
            querySelector:()=>null,querySelectorAll:()=>[],getElementById:()=>null,addEventListener(){}}
          globalThis.addEventListener=()=>{}
          const bay=await import(url+'bay.js'), [couch,me,here]=JSON.parse(process.argv[2]), out=[]
          const state=now=>({players:[{region:here?3:4},{region:3}],scene:{trip:{bay:{phase:'rain',now,houses:[],houseAt:[],sites:{},
            hits:[null,51],scene:{kind:'rain',at:50,seats:[0,1]}}}}})
          for(let k=0;k<30;k++) bay.sounds(state(49.5+k*.1),100+k*.1,me,1,cue=>out.push(cue),couch)
          console.log(JSON.stringify(out))"""
        run = subprocess.run(['node', '--input-type=module', '-e', script, str(Path(bay.__file__).parents[2]/'web'),
                              json.dumps([couch, seat, friend_here])], capture_output=True, text=True)
        self.assertEqual('', run.stderr)
        return sorted(json.loads(run.stdout))

    def test_one_of_two_pages_plays_on_one_screen(self):
        self.assertEqual(['dragonRoar', 'splash'], self.heard(True, 0))
        self.assertEqual([], self.heard(True, 1))

    def test_the_second_page_plays_what_the_first_does_not_get(self):
        self.assertEqual(['dragonRoar', 'splash'], self.heard(True, 1, friend_here=False))

    def test_online_everybody_hears_it(self):
        self.assertEqual(['dragonRoar'], self.heard(False, 0))
        self.assertEqual(['dragonRoar', 'splash'], self.heard(False, 1))


class SaveTest(BayStoryTest):
    def test_reload_keeps_the_stage(self):
        self.enter()
        self.rescue(0, WEST)
        self.beat(0, MAST)
        f = self.restore()
        self.assertEqual('burn', f.bay_phase())
        self.assertEqual('held', f.bay_site(MAST)['state'])
        self.assertNotIn('leave', f.bay_site(MAST))
        self.untie(0, MAST)
        self.assertEqual(list(bay_data.DAMAGE[2]), f.bay_target())

    def test_reload_in_the_middle_of_the_ending_carries_on(self):
        self.enter()
        self.calm()
        f = self.restore()
        self.put(0, 46, 36)
        self.finish()
        self.assertIn(bay_data.BYE, f.flags)

    def test_reload_after_the_rain_carries_on(self):
        self.enter()
        self.calm()
        self.run_for(.2)
        self.f.act(0, 'dismiss', None)
        self.run_for(bay_data.SCENES['rain']+.3)
        self.f.act(0, 'dismiss', None)
        f = self.restore()
        self.put(0, 46, 36)
        self.run_for(.2)
        self.assertEqual('plank', f.bay_scene['kind'])

    def test_old_saves_that_settled_the_bay_are_calm(self):
        f = self.f
        f.seen[0][GYARADOS] = '胜利'
        f = self.restore()
        self.assertTrue(f.bay_legacy())
        self.assertEqual(['fixed']*5, f.bay_target())
        self.assertEqual('calm', f.bay_phase())
        self.put(0, 41, 31)
        self.run_for(1)
        # the earlier scene is not repeated; it simply waits by the pier
        self.assertEqual('home', f.bay_scene['kind'])
        self.assertIsNotNone(f.nearest(0, GYARADOS))

    def test_old_bonded_gyarados_stays_with_its_owner(self):
        from battle.encounter import member
        f = self.f
        f.add_mon(0, dict(member('magikarp', 7, BAY), form='gyarados', bond=GYARADOS))
        f.seen[0]['caught:'+GYARADOS] = True
        f = self.restore()
        self.assertEqual(GYARADOS, f.books[0][-1]['bond'])
        self.assertIsNone(f.nearest(0, GYARADOS))
        self.assertIsNotNone(self.open(0, CARP))

    def test_old_nets_do_not_skip_the_story(self):
        self.f.flags.update(net0='x', net1='x')
        self.assertEqual('before', self.restore().bay_phase())

    def test_player_inside_a_new_house_is_moved(self):
        self.put(0, 51, 27)
        f = self.restore()
        self.assertTrue(clear(f.players[0]['pos'], BAY, f.walls(0, BAY)))


class SoloTest(BayStoryTest):
    solo = True

    def test_whole_story_alone(self):
        f = self.f
        self.enter()
        self.calm()
        self.finish(0, 'join')
        self.assertIn(CARP, f.flags)
        self.assertEqual('calm', f.bay_phase())

    def test_partner_can_join_the_last_fight(self):
        f = self.f
        self.enter()
        for key in SITES:
            self.rescue(0, key)
        self.open(0, GYARADOS)
        self.choose(0, 'coop')
        self.assertTrue(f.fights[0].coop)
        f.finish_trial(f.fights[0], 'A')
        f.close_result(0)
        self.finish()


class MapTest(unittest.TestCase):
    def test_village_is_reachable_from_every_gate(self):
        for g in GATES[BAY]:
            if g['kind'] == 'gate':
                for key in (*SITES, *bay_data.VILLAGERS, *HOUSES, GYARADOS, CARP):
                    s = SPOTS[key]
                    self.assertTrue(route(center(g['x'], g['y']), center(s['x'], s['y']), BAY, travel=True), (g['name'], key))

    def test_villagers_always_stand_on_free_ground(self):
        rows = MAPS[BAY]['rows']
        for x, y in [*bay_data.HIDE.values(), *bay_data.AFTER.values(), *bay_data.MEND_AT.values()]:
            self.assertIn(rows[y][x], PASSABLE)


class ServedFilesTest(unittest.TestCase):
    """All modules and animations used by the picture are served."""
    def test_modules_and_animations_are_served(self):
        from transport import resources
        for path in ('/bay.js', '/bay_art.js'):
            self.assertTrue(Path(resources.FILES[path]).is_file(), path)
        for form in ('gyarados', 'magikarp'):
            self.assertLessEqual({'Attack', 'Hurt', 'Sleep'}, set(resources.STORY_ANIMS[form]), form)


class NewsOfTheRoad(BayStoryTest):
    def test_the_open_road_waits_for_the_farewell(self):
        """The old photo is already found when Gyarados is beaten."""
        for solo in (False, True):
            with self.subTest(solo=solo):
                self.start(solo)
                f = self.f
                for row in f.seen:
                    row.update(tide='胜利', wind='胜利')
                f.flags['road'] = '1'
                for part in PARTS[:3]:
                    f.flags.update(part)
                self.enter(*(0,) if solo else (0, 1))
                for key in SITES:
                    self.rescue(0, key)
                f.flags[bay_data.PHOTO] = '1'
                self.put(0, 50, 33)
                self.put(1, 50, 34)
                f.tide_story['active'] = True
                self.run_for(1)
                told = hear(f)
                self.beat(0, GYARADOS)
                for i in f.bay_seats():
                    if f.results[i]:
                        f.close_result(i)
                self.finish()
                self.assertEqual([], told)
                for i in f.bay_seats():
                    f.act(i, 'dismiss', None)
                self.run_for(12)
                self.assertEqual(1, len(told))


if __name__ == '__main__':
    unittest.main()
