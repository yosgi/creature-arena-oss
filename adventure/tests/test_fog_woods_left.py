"""The misty woods when one of the two is gone: nobody is held for longer than a limit the server keeps, nobody
speaks for a friend who is not there, and the story goes on. Every step of scenes 12 and 13 and of egg 6."""
import copy
import os
import unittest

from stories import fog, fog_data
from stories.fog import (
    BRIDGE, DETOUR, DITCH, ENDING, ENTER, FOUND, FOX, GRANNY, HEARD, HOLLOW, LEAD, PRINTS, ROUTE,
    STRAIGHT, THIN, WON, WOODS)
from stories.lake import LAKE
from world.regions import center

import test_fog_dream
from test_fog_story import Helpers

LIMIT = 75  # seconds after which whoever is left walks again, in the story
EGG = 120  # and in the egg


class Left(Helpers):
    dt = .25

    def steps(self):
        """Name -> a game that has just come to this step of the story, with both there."""
        out = {}

        def keep(name):
            out[name] = copy.deepcopy(self.g)

        self.setUp()
        for i in (0, 1):
            self.put(i, (4+i, 24))
        self.tick()
        self.assertEqual([ENTER, ENTER], [self.panel(0), self.panel(1)])
        keep('the talk at the bridge')
        self.shut(0)
        keep('one has read it')
        self.shut(1)
        self.assertTrue(self.f.fog_parting)
        keep('the mist rises')
        self.tick(3)
        keep('the mist lifts')
        self.lift()
        keep('apart')
        self.look(0, LEAD)
        keep('one talks')
        self.look(1, GRANNY)
        keep('both talk')
        self.shut(0)
        keep('one has talked')
        self.shut(1)
        self.assertIn(THIN, self.f.flags)
        keep('together again')
        for i in (0, 1):
            self.shut(i)
        self.look(1, BRIDGE)
        keep('the choice')
        both = self.g
        for way in (STRAIGHT, DETOUR):
            self.g = copy.deepcopy(both)
            f = self.f = self.g.field
            for i in (0, 1):
                self.shut(i)
            f.flags[ROUTE] = way
            if way == STRAIGHT:
                keep('before the fight')
                f.flags[WON] = '1'
            keep(way+' chosen')
            if way == DETOUR:
                f.flags.update(dict.fromkeys(FOUND, '1'))
            for i in (0, 1):
                self.at(i, HOLLOW if way == STRAIGHT else DITCH)
            f.act(0, 'site', HOLLOW if way == STRAIGHT else DITCH)
            keep(way+' the fox')
            self.pick(0, 'tap')
            keep(way+' the comb')
            f.flags['fog_combed'] = '3'
            for i in (0, 1):
                self.shut(i)
                self.put(i, (9+i, 24))
            keep(way+' back')
            f.act(0, 'site', BRIDGE)
            self.tick()
            self.assertEqual(ENDING, self.panel(0))
            keep(way+' the ending')
            self.shut(0)
            keep(way+' one has read the ending')
        return out

    def dreams(self):
        out = {}
        for end in (DETOUR, STRAIGHT):
            for seat in (0, 1):
                d = test_fog_dream.Dream('test_without_celebi_the_fox_only_waits')
                d.setUp()
                d.before(end, seat=seat)
                if end == DETOUR:
                    d.ask()
                else:
                    d.f.act(seat, 'site', LEAD)
                for phase in ('back', 'walk', *(('home', 'comb', 'dawn') if end == DETOUR else ('left', 'home')), 'forth'):
                    d.until(phase, 220, .25)
                    out[f'{end} dream of {seat}, {phase}'] = copy.deepcopy(d.g)
        return out

    def test_whoever_comes_back_stands_where_they_were(self):
        """Without a connection one walks behind the friend; back again they do not stand beside each other unseen."""
        for gone in (0, 1):
            for seconds in (2, 8, 40):
                with self.subTest(gone=gone, seconds=seconds):
                    self.setUp()
                    f = self.f
                    self.enter()
                    at = list(f.players[gone]['pos'])
                    f.set_presence([gone == 0, gone == 1])
                    self.tick(seconds)
                    f.set_presence([False, False])
                    self.tick()
                    self.assertTrue(f.fog_apart())
                    self.assertEqual(at, list(f.players[gone]['pos']))

    def test_the_fox_stays_with_a_trainer_in_a_battle(self):
        """A long battle is no controller put down; only after it, and a minute without a press, does the fox change over."""
        f = self.f
        self.enter()
        f.flags.update({HEARD[LEAD]: '0', HEARD[GRANNY]: '1', THIN: '1', ROUTE: DETOUR, FOX: '0'})
        self.put(0, (20, 24))
        self.put(1, (22, 24))
        f.pressed_at = [f.now-90, f.now]
        f.fights[0] = object()
        f.fog_hand_over([0, 1])
        self.assertEqual('0', f.flags[FOX])
        f.fights[0] = None
        f.fog_hand_over([0, 1])
        self.assertEqual('1', f.flags[FOX])

    def leave(self, i, how):
        f = self.f
        if how == 'offline':
            f.set_presence([i == 0, i == 1])
        elif how == 'another map':
            f.panel[i] = None
            self.put(i, (20, 20), LAKE)
        elif how == 'battle':
            f.panel[i] = None
            f.result(i, dict(title='', won=True)) if hasattr(f, 'result') else f.results.__setitem__(i, dict(win=True))
        # else the controller lies on the table, whatever is open

    def answer(self, i, way):
        """Whoever is left reads what is open and takes the first way on."""
        f = self.f
        q = f.panel[i]
        if not q:
            return
        buttons = [c for c, _ in f.actions(i)['buttons']]
        cmd = next((c for c in (way, 'tap', 'follow', 'comb') if c in buttons), None)
        if cmd in (STRAIGHT, DETOUR) and f.joint(i):
            f.act(i, 'pledge', [q[1], cmd])
        elif cmd:
            f.act(i, 'resolve', [q[1], cmd])
        else:
            f.act(i, 'dismiss', None)

    def walks(self, i):
        """Whether the page and the server let this trainer take a step just now."""
        f = self.f
        misty = f.fog_view(i).get('misty', {})
        if f.held(i) or f.panel[i] or misty.get('arrive') or misty.get('hush') or str(i) in misty.get('dream', {}).get('seats', {}):
            return False
        at = list(f.players[i]['pos'])
        for way in ([0, 1], [1, 0], [-1, 0], [0, -1]):
            f.act(i, 'axis', way)
            f.tick(.1)
            f.act(i, 'axis', [0, 0])
            if at != list(f.players[i]['pos']):
                return True
        return False

    def go_on(self, i, way):
        """One step of the story for whoever is left, as the journal says it."""
        f = self.f
        goal = f.fog_goal(i)
        if goal and goal in fog.SPOT_KEYS and f.players[i]['region'] == WOODS:
            if goal != fog.TAG:
                self.assertTrue(f.fog_visible(goal) and f.fog_seat_visible(i, goal), f'the journal names {goal}, which is not there')
            if goal == LEAD and f.fog_route() == STRAIGHT:
                f.flags[WON] = '1'  # the fight itself is not the matter here
                return
            self.at(i, goal)
            f.act(i, 'site', goal)

    def left(self, name, game, on, how):
        self.g = copy.deepcopy(game)
        f = self.f = self.g.field
        egg = bool(f.fog_dream)
        kind = f.fog_dream['kind'] if egg else None
        self.leave(1-on, how)
        way = f.fog_route() or DETOUR
        limit, free = EGG if egg else LIMIT, None
        start = f.now
        while f.now-start < limit:
            self.answer(on, way)
            f.pressed_at[on] = f.now
            f.tick(self.dt)
            if self.walks(on):
                free = f.now-start
                break
        self.assertIsNotNone(free, f'held for {limit} s')
        if egg:
            self.assertIsNone(f.fog_dream)
            return free, f.egg_seen(kind)
        for n in range(round(420/self.dt)):
            if f.fog_done():
                break
            if n % 8 == 0:
                self.go_on(on, way)
            self.answer(on, way)
            f.pressed_at[on] = f.now
            f.tick(self.dt)
        self.assertTrue(f.fog_done(), f'the story stands still at {f.fog_goal(on)}, {f.panel}')
        return free, None

    def sweep(self, steps):
        for name, game in steps.items():
            for on in (0, 1):
                for how in ('offline', 'another map', 'controller down', 'battle'):
                    with self.subTest(step=name, left=on, friend=how):
                        free = self.left(name, game, on, how)
                        if os.environ.get('SWEEP'):
                            print(f'{name:45} {on} {how:16} {free[0]:6.1f} {free[1]}', flush=True)

    def test_whoever_is_left_in_the_story_goes_on(self):
        self.sweep(self.steps())

    def test_whoever_is_left_in_the_egg_goes_on(self):
        self.sweep(self.dreams())


class Reviewed(Helpers):
    """What the first review of the code proved wrong."""
    def run_dream(self, end, seat, gone):
        d = test_fog_dream.Dream('test_without_celebi_the_fox_only_waits')
        d.setUp()
        d.before(end, seat=seat)
        f = d.f
        d.ask() if end == DETOUR else f.act(seat, 'site', LEAD)
        d.until('walk')
        f.set_presence([gone == 0, gone == 1])
        on = 1-gone
        for n in range(1800):  # three minutes; whoever is left does what they are asked
            if end == STRAIGHT:
                f.act(on, 'axis', [0, 1] if n % 40 < 20 and f.players[on]['pos'][1] < 492 else [0, 0])
            f.tick(.1)
            if not f.fog_dream:
                return
        at = list(f.players[on]['pos'])
        f.act(on, 'axis', [1, 0])
        f.tick(.3)
        self.fail(f"still {f.fog_dream['phase']} after 180 s, {f.fog_dream['seats']}, offline {gone}, "
                  f"the other one can walk: {at != f.players[on]['pos']}")

    def test_1a_evening_ends_when_the_fox_drops_out(self):
        self.run_dream(DETOUR, 1, 0)

    def test_1b_front_ends_when_the_second_drops_out(self):
        self.run_dream(STRAIGHT, 0, 1)

    def test_2_reader_who_is_done_with_the_ending_is_free(self):
        f = self.f
        self.enter()
        f.flags.update({HEARD[LEAD]: '0', HEARD[GRANNY]: '1', THIN: '1', ROUTE: DETOUR, FOX: '0'})
        self.put(0, (9, 24))
        self.put(1, (10, 24))
        self.tick(1)
        for i in (0, 1):
            self.shut(i)
        f.act(0, 'site', BRIDGE)
        self.tick()
        self.shut(0)
        self.tick(50)
        self.assertEqual([None, ENDING], [self.panel(0), self.panel(1)])
        # walking.js: inTheDark() = hushed and no story box open: no step, no key
        self.assertFalse(f.fog_view(0)['misty'].get('hush'), 'the page of 1P is dead for as long as 2P reads')
        # From a minute on 2P counts as asleep: 1P hears of the open road, and 2P when they are back.
        self.tick(12)
        self.assertEqual(['word', ENDING], [self.panel(0), self.panel(1)])
        self.shut(0)
        self.tick(1)
        self.assertEqual([None, ENDING], [self.panel(0), self.panel(1)])
        self.assertFalse(f.fog_view(0)['misty'].get('hush'))
        self.shut(1)
        self.tick(10)
        self.assertEqual('word', self.panel(1))

    def test_3_friend_asleep_in_the_talk(self):
        f = self.f
        self.enter()
        self.look(0, LEAD)
        self.shut(0)
        self.look(1, GRANNY)
        for _ in range(300):
            f.pressed_at[0] = f.now
            self.tick(1)
        goal = f.goal(0)['id']
        self.assertTrue(THIN in f.flags or f.fog_may_go(0) or f.fog_seat_visible(0, goal) and goal in fog_data.STRAYS,
                        f'after 300 s: apart {f.fog_apart()}, goal {goal}, which 1P cannot see')

    def test_4_nobody_speaks_for_a_friend_on_another_map(self):
        for end, key in ((STRAIGHT, HOLLOW), (DETOUR, PRINTS[0])):
            with self.subTest(end):
                self.setUp()
                f = self.f
                self.part()
                f.flags[ROUTE] = end
                if end == STRAIGHT:
                    f.flags[WON] = '1'
                me = 0 if end == STRAIGHT else 1
                self.put(1-me, (20, 20), LAKE)
                self.tick(1)
                self.look(me, key)
                rows = f.actions(me)['dialogue']
                self.assertNotIn(f.players[1-me]['name'], [str(r['speaker']) for r in rows], rows)

    def test_5_a_press_for_the_map_does_not_close_the_talk_at_the_bridge(self):
        f = self.f
        for i in (0, 1):
            self.put(i, (4+i, 24))
        self.tick(.1)
        self.assertEqual([ENTER, ENTER], [self.panel(0), self.panel(1)])
        f.act(0, 'interact', 0)  # what key F sends at the road sign before the box is drawn
        self.assertEqual([ENTER, ENTER], [self.panel(0), self.panel(1)])


if __name__ == '__main__':
    unittest.main()
