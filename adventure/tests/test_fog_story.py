"""The misty woods, "Whose home is the mist": out of sight while separated, two meetings, the
shared choice, both endings, who hosts held days, saves and old saves.
"""
import copy
import json
import shutil
import subprocess
import tempfile
import unittest
from math import dist
from pathlib import Path
from unittest import mock

from field.staging import fits, meets
from field.wild import Field
from activities.life import HOUR
from rooms.session import Adventure
from stories import chapter4, fog, fog_apart
from stories.fog_apart import PARTED
from stories.fog import (
    ASIDE, BEFORE_HER, BRIDGE, COMBED, DETOUR, DITCH, END, ENDING, ENTER, FADE, FOUND, FOX, GRANNY, GROOM, HEARD,
    HOLLOW, LEAD, PRINTS, ROUTE, START, STRAIGHT, THIN, THIN_TALK, WON, WOODS,
)
from stories.lake import FIRST, LAKE, LAPRAS, NET
from world.places import SPOTS
from world.regions import GATES, TILE, Z, cell, center, clear

from test_saves import restored, room

HALL = Z('room.homing_hall')
ENTRY = (4, 24)


def ready(f):
    f.tide_story.update(active=True, accepted=True, met=True, heard=True, choice=['keep', 'keep'], opening=[True, True])
    f.flags.update({'ranch_fraud': 'done', 'road': 'clear', FIRST: 'met', NET: 'free', 'spring': 'clear', LAPRAS: 'joined'})
    for i in (0, 1):
        f.panel[i] = None


class Helpers(unittest.TestCase):
    solo = False

    def setUp(self):
        self.g = self.game()
        self.f = self.g.field

    def game(self, solo=False):
        g = Adventure()
        if solo:
            g.start_solo(g.revision, dict(name='小林', look=0))
            g.choose(0, [0])
        else:
            g.players[0]['name'], g.players[1]['name'] = '小青', '小岚'
            g.open_picker()
            g.choose(0, [0])
            g.choose(1, [1])
        ready(g.field)
        return g

    def put(self, i, xy, z=WOODS):
        self.f.stop(i)
        self.f.players[i].update(region=z, pos=center(*xy))

    def at(self, i, key):
        # Nobody can stand where Weezing floats.
        self.put(i, PARTED[LEAD] if key == LEAD else (SPOTS[key]['x'], SPOTS[key]['y']), SPOTS[key]['z'])

    def tick(self, seconds=.2):
        for _ in range(max(1, round(seconds/.1))):
            self.f.tick(.1)

    def shut(self, i):
        self.f.act(i, 'dismiss', None)
        self.tick()

    def panel(self, i):
        return self.f.panel[i][0] if self.f.panel[i] else None

    def look(self, i, key):
        self.at(i, key)
        self.f.act(i, 'site', key)
        return self.f.actions(i) if self.f.panel[i] else None

    def pick(self, i, cmd):
        a = self.f.actions(i)
        self.assertIn(cmd, dict(a['buttons']), a['text'])
        if cmd in (STRAIGHT, DETOUR, 'keep', 'switch') and self.f.joint(i):
            return self.hold(cmd)
        self.f.act(i, 'resolve', [a['ticket'], cmd])

    def hold(self, *cmds):
        """Both hold a choice until it counts."""
        f = self.f
        f.tick_dialogue()
        for j in (0, 1):
            if not f.joint(j):  # still reading something else
                f.act(j, 'dismiss', None)
            if f.panel[j]:
                f.act(j, 'pledge', [f.panel[j][1], None])  # let go of the last one
        for _ in range(15):
            for j in (0, 1):
                if f.panel[j]:
                    f.act(j, 'pledge', [f.panel[j][1], cmds[j % len(cmds)]])
            self.tick(.1)

    def enter(self, seats=(0, 1)):
        for i in seats:
            self.put(i, (ENTRY[0]+i, ENTRY[1]))
        self.tick()
        for i in seats:
            if self.panel(i) == ENTER:
                self.shut(i)
        self.lift()

    def lift(self, dt=.1):
        """Until the mist that takes them has lifted again."""
        for _ in range(round(8/dt)):
            if not self.f.fog_parting:
                return
            self.f.tick(dt)
        self.fail('the mist never lifts')

    def hidden(self, i):
        v = self.g.view(i)
        return v['players'][1-i]['region'] == -1 and v['scene']['trip']['apart']

    def reload(self, prepare):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            self.f = f = r.game.field
            self.g = r.game
            for p, name in zip(f.players, ('小青', '小岚')):
                p['name'] = name
            ready(f)
            prepare()
            r.save()
            back = restored(r.path)
            self.g, self.f = back.game, back.game.field
            return self.f

    def part(self):
        """Finish both meetings. In solo play the companion takes the second one."""
        solo = self.f.solo
        self.enter((0, 1))
        self.look(0, LEAD)
        self.shut(0)
        if solo:
            self.other_side()
            self.shut(0)
            self.reunion()
        else:
            self.look(1, GRANNY)
            self.shut(1)
        self.assertIn(THIN, self.f.flags)
        for i in self.f.fog_seats():
            self.shut(i)

    def other_side(self):
        """Playing alone: the picture goes to where the companion is, then somebody speaks."""
        self.assertIsNone(self.panel(0))
        self.tick()
        if self.f.fog_call:  # she rings, and the player goes there
            self.put(0, self.f.fog_call[1][1:])
            self.tick()
        self.assertIn('aside', self.f.trip_view(0))
        self.tick(2)
        self.assertEqual(ASIDE, self.panel(0))

    def reunion(self, dt=.1):
        for _ in range(round(10/dt)):
            if self.panel(0):
                break
            self.f.tick(dt)
        self.assertEqual(THIN_TALK, self.panel(0))

    def choose(self, route, i=0):
        self.look(i, BRIDGE)
        self.pick(i, route)
        self.assertEqual(route, self.f.flags[ROUTE])

    def fight(self, outcome, i=0):
        self.look(i, LEAD)
        self.pick(i, 'fight')
        self.f.finish_trial(self.f.fights[i], outcome)
        self.f.act(i, 'ok', None)

    def comb(self, i):
        for n in range(fog.TANGLES):
            self.assertEqual(GROOM, self.panel(i))
            self.assertEqual(fog.TANGLES-n, self.f.trip_view(i)['fox']['left'])
            self.pick(i, 'comb')
        self.assertEqual([], self.f.actions(i)['buttons'])
        self.assertTrue(self.f.trip_view(i)['fox']['stroke'])
        self.shut(i)

    def straight(self, i=0):
        self.part()
        self.choose(STRAIGHT, i)
        self.fight('A', i)
        self.assertEqual(FADE, self.panel(i))
        self.shut(i)
        self.look(i, HOLLOW)
        self.pick(i, 'tap')
        self.comb(i)
        self.look(i, BRIDGE)
        self.assertEqual(ENDING, self.panel(i))

    def detour(self, i=0):
        self.part()
        self.choose(DETOUR, i)
        for k in PRINTS:
            self.look(i, k)
            self.pick(i, 'follow')
        self.look(i, DITCH)
        self.pick(i, 'tap')
        self.comb(i)
        self.look(i, BRIDGE)
        self.assertEqual(ENDING, self.panel(i))


class Apart(Helpers):
    def test_nobody_stands_where_the_fox_comes_to_her(self):
        for solo in (False, True):
            for start in ((12, 24), (4, 24), (9, 25), (12, 20), (6, 23)):
                with self.subTest(solo=solo, start=start):
                    self.g = self.game(solo=solo)
                    f = self.f = self.g.field
                    f.flags.update({START: '1', HEARD[LEAD]: '0', HEARD[GRANNY]: '1', THIN: '1', ROUTE: DETOUR,
                                    FOUND[0]: '1', FOUND[1]: '1', FOX: '0'})
                    if not clear(center(*start), WOODS):
                        continue
                    self.put(0, start)
                    self.put(1, (13, 24))
                    f.act(0, 'site', BRIDGE)
                    self.tick(5)
                    self.assertTrue(f.panel[0])
                    self.assertNotIn(cell(f.players[0]['pos']), BEFORE_HER)

    def test_crossing_the_bridge_separates_both(self):
        f = self.f
        for i in (0, 1):
            self.put(i, (58, 24), LAKE)
        self.tick()
        self.assertNotIn(START, f.flags)
        gate = next(g for g in GATES[LAKE] if g['to'] == WOODS)
        f.cross(0, gate)
        self.tick()
        self.assertEqual(ENTER, self.panel(0))
        self.assertEqual(ENTER, self.panel(1))
        self.assertIn('谁也没有听见回答', f.actions(1)['text'])
        # Side by side while they say it; the mist takes them when one of the two has read to the end.
        self.assertFalse(self.hidden(0) or self.hidden(1))
        self.assertLess(dist(f.players[0]['pos'], f.players[1]['pos']), 60)
        self.tick(3)
        self.assertFalse(self.hidden(0) or self.hidden(1))
        self.shut(1)
        self.assertEqual({}, f.fog_parting)  # the slower one may read on for a little
        self.assertTrue(f.fog_stage_view(1)['arrive'])
        self.tick(6.2)
        # It rises first: nobody vanishes or jumps before it covers the whole picture.
        self.assertFalse(self.hidden(0) or self.hidden(1))
        self.assertEqual({'0': 'rise', '1': 'rise'}, f.fog_stage_view(0)['part'])
        self.assertLess(dist(f.players[0]['pos'], f.players[1]['pos']), 60)
        self.tick(2)
        self.assertTrue(self.hidden(0) and self.hidden(1))
        self.assertEqual({'0': 'rise', '1': 'rise'}, f.fog_stage_view(0)['part'])
        self.lift()
        self.assertEqual(ENTER, self.panel(0))  # the other reads on
        self.apart_for_real()

    def apart_for_real(self):
        f = self.f
        self.assertEqual([center(*PARTED[LEAD]), center(*PARTED[GRANNY])], [list(p['pos']) for p in f.players])
        for i in (0, 1):
            self.assertIn('fog_parted', f.seen[i])

    def test_the_mist_does_not_wait_for_a_slow_reader(self):
        f = self.f
        for i in (0, 1):
            self.put(i, (ENTRY[0]+i, ENTRY[1]))
        self.tick()
        self.assertFalse(self.hidden(0))
        self.tick(23)
        self.assertTrue(self.hidden(0) and self.hidden(1))
        self.lift()
        self.apart_for_real()
        self.shut(0)
        self.shut(1)
        self.assertEqual({}, f.fog_parting)  # and not a second time

    def test_the_mist_takes_them_at_every_step_size(self):
        for solo in (False, True):
            for dt in (.1, .075, 1/30, .025):
                with self.subTest(solo=solo, dt=dt):
                    self.g = self.game(solo=solo)
                    f = self.f = self.g.field
                    for i in (0, 1):
                        self.put(i, (ENTRY[0]+i, ENTRY[1]))
                    f.tick(dt)
                    f.act(0, 'dismiss', None)
                    f.act(1, 'dismiss', None)
                    f.tick(dt)
                    self.assertTrue(f.fog_parting)
                    f.act(0, 'axis', [1, 0])
                    self.lift(dt)
                    self.assertLess(dist(f.players[0]['pos'], center(*PARTED[LEAD])), 6*24)
                    if not solo:  # a companion or a friend who is offline comes after, out of sight
                        self.assertLess(dist(f.players[1]['pos'], center(*PARTED[GRANNY])), 30)
                    self.assertTrue(self.hidden(0))

    def test_under_the_white_nothing_can_be_pressed(self):
        f = self.f
        for i in (0, 1):
            self.put(i, (ENTRY[0]+i, ENTRY[1]))
        self.tick()
        self.shut(0)
        self.tick(1)
        for cmd, value in (('meet', None), ('interact', dict(gate=0)), ('duel', None), ('goal', None), ('axis', [1, 0])):
            f.act(1, cmd, value)
        at = list(f.players[1]['pos'])
        self.tick(.3)
        self.assertIsNone(f.invite)
        self.assertIsNone(f.walk_to[1])
        self.assertEqual(at, list(f.players[1]['pos']))
        self.lift()

    def test_one_who_drops_out_on_the_bridge_leaves_no_crossing(self):
        f = self.f
        for i in (0, 1):
            self.put(i, (ENTRY[0]+i, ENTRY[1]))
        self.tick()
        f.offline[1] = True
        self.tick()
        self.assertFalse(f.fog_crossing())
        self.shut(0)
        self.lift()
        self.assertEqual(center(*PARTED[LEAD]), list(f.players[0]['pos']))
        f.offline[1] = False
        self.put(1, ENTRY)  # back at the bridge: the mist takes them there, to the other place
        self.tick()
        self.shut(1)
        self.lift()
        self.apart_for_real()

    def test_a_short_break_on_the_bridge_still_finds_them_together(self):
        for back in (2, 30):
            with self.subTest(back=back):
                self.setUp()
                f = self.f
                for i in (0, 1):
                    self.put(i, (ENTRY[0]+i, ENTRY[1]))
                f.offline[1] = True
                self.tick(back)
                f.offline[1] = False
                self.tick()
                self.assertEqual(1 if back == 2 else 2, f.seen[0][ENTER])
                self.assertEqual([ENTER, ENTER], [self.panel(i) for i in (0, 1)])
                for i in (0, 1):
                    if f.panel[i]:
                        self.shut(i)
                self.lift()
                self.apart_for_real()

    def test_one_who_drops_out_under_the_mist(self):
        f = self.f
        for i in (0, 1):
            self.put(i, (ENTRY[0]+i, ENTRY[1]))
        self.tick()
        self.shut(0)
        self.tick(6.2)
        self.assertTrue(f.fog_parting)
        f.offline[1] = True
        self.lift()
        self.assertEqual(center(*PARTED[LEAD]), list(f.players[0]['pos']))
        self.assertTrue(self.hidden(0))
        f.offline[1] = False
        self.tick(1)
        self.assertEqual({}, f.fog_parting)
        self.assertTrue(self.hidden(0) and self.hidden(1))

    def test_who_comes_later_is_put_where_nobody_is(self):
        for first in (0, 1):
            with self.subTest(first=first):
                self.setUp()
                f = self.f
                self.put(1-first, (58, 24), LAKE)
                self.enter((first,))
                self.assertIn('fog_parted', f.seen[first])
                self.assertNotIn('fog_parted', f.seen[1-first])
                self.enter((1-first,))
                self.apart_for_real()

    def test_a_restart_in_the_middle_takes_them_after_all(self):
        def crossing():
            for i in (0, 1):
                self.put(i, (ENTRY[0]+i, ENTRY[1]))
            self.tick()
            self.shut(0)
            self.tick(6.2)
            self.assertTrue(self.f.fog_parting)
        f = self.reload(crossing)
        for i in (0, 1):
            f.panel[i] = None
        self.tick()
        self.assertTrue(f.fog_parting)
        self.lift()
        self.assertEqual(ENTER, self.panel(1))  # what was not read to the end is told again first
        self.shut(1)
        self.lift()
        self.apart_for_real()

    PRESSES = (('interact', 0), ('interact', dict(play='fw_bell0')), ('interact', [6, 22]), ('site', GRANNY), ('approach', 1),
               ('goal', None), ('meet', None), ('duel', None), ('mark', None), ('axis', [-1, 0]), ('axis', [1, 0]),
               ('move', [60, 588]), ('sneak', None), ('fish', None), ('rest', None), ('sign', 0), ('skill', 0),
               ('throw', 1), ('challenge', 1), ('ride', None), ('lead', 0), ('bye', None), ('search', None))

    def test_no_press_on_the_way_in_costs_anybody_the_talk(self):
        """Either seat, every kind of press, at any moment from the first step off the bridge: the page still shows
        the title card while the talk is open already. Both hear it from the first line, side by side."""
        base = self.g
        gate = next(g for g in GATES[LAKE] if g['to'] == WOODS)
        for i in (0, 1):
            self.put(i, (58, 24), LAKE)
        self.tick()
        for seat in (0, 1):
            for action, value in self.PRESSES:
                for step in (0, 1, 2, 5, 12, 25):
                    for walker in (0, 1):
                        with self.subTest(seat=seat, action=action, value=value, step=step, walker=walker):
                            self.g = copy.deepcopy(base)
                            f = self.f = self.g.field
                            f.cross(walker, gate)
                            for n in range(30):
                                if n == step:
                                    f.act(seat, action, value)
                                f.tick(.1)
                            self.assertEqual([ENTER, ENTER], [self.panel(i) for i in (0, 1)])
                            self.assertEqual([1, 1], [f.seen[i][ENTER] for i in (0, 1)])
                            self.assertEqual({}, f.fog_parting)
                            self.assertEqual([WOODS]*2, [p['region'] for p in f.players])
                            self.assertLess(dist(f.players[0]['pos'], f.players[1]['pos']), 60)
                            self.assertIsNone(f.invite)

    def test_nobody_walks_into_weezing(self):
        """From every side, with every step size; and whoever stands before it can talk to it."""
        for solo in (False, True):
            self.g = self.game(solo=solo)
            self.f = self.g.field
            self.enter()
            base = self.g
            for start, way in (((30, 20), [0, -1]), ((30, 21), [0, -1]), ((27, 18), [1, 0]), ((33, 18), [-1, 0]), ((30, 15), [0, 1]),
                               ((28, 20), [.7, -.7]), ((32, 20), [-.7, -.7])):
                for dt in (.1, .075, 1/30, .025):
                    with self.subTest(solo=solo, start=start, dt=dt):
                        self.g = copy.deepcopy(base)
                        f = self.f = self.g.field
                        self.put(0, start)
                        for _ in range(round(3/dt)):
                            f.act(0, 'axis', way)
                            f.tick(dt)
                            self.assertNotIn(cell(f.players[0]['pos']), fog.UNDER_IT)
                        f.act(0, 'axis', [0, 0])
                        if way in ([0, -1], [1, 0], [-1, 0]):
                            f.act(0, 'site', LEAD)
                            for _ in range(50):  # whoever slid round it comes back first
                                f.tick(.1)
                            self.assertEqual(LEAD, self.panel(0))
                            self.assertNotIn(cell(f.players[0]['pos']), fog.UNDER_IT)

    def test_no_press_just_before_the_bridge_costs_anybody_the_talk(self):
        """The same in the last seconds at the lake: whoever goes over, both arrive and both hear it from the start."""
        base = self.g
        gate = next(g for g in GATES[LAKE] if g['to'] == WOODS)
        for i in (0, 1):
            self.put(i, (58, 24), LAKE)
        self.tick()
        for seat in (0, 1):
            for action, value in self.PRESSES:
                for before in (0, 3, 20):
                    for walker in (0, 1):
                        with self.subTest(seat=seat, action=action, value=value, before=before, walker=walker):
                            self.g = copy.deepcopy(base)
                            f = self.f = self.g.field
                            f.act(seat, action, value)
                            for _ in range(before):
                                f.tick(.1)
                            here = f.players[seat]
                            if here['region'] == LAKE and dist(here['pos'], center(58, 24)) > 2*TILE:
                                f.stop(seat)  # it led away to something at the lake: they turn round
                                self.put(seat, (58, 24), LAKE)
                            for _ in range(80):  # a friend who is busy at the lake is waited for
                                if f.players[walker]['region'] == WOODS:
                                    break
                                f.invite = None  # an offered duel keeps them at the lake until the friend has said no
                                f.cross(walker, gate)
                                f.tick(.1)
                            for _ in range(30):
                                f.tick(.1)
                            self.assertEqual([WOODS]*2, [p['region'] for p in f.players])
                            self.assertEqual([ENTER, ENTER], [self.panel(i) for i in (0, 1)])
                            self.assertEqual({}, f.fog_parting)

    def test_who_passes_the_bridge_again_is_not_taken_a_second_time(self):
        f = self.f
        self.enter()
        for save in ('now', 'old'):
            with self.subTest(save):
                if save == 'old':  # read before the mist took anybody away
                    f.seen[1].pop('fog_parted')
                for xy in ((9, 16), (8, 24), (5, 24)):
                    self.put(1, xy)
                    self.tick(1)
                    self.assertEqual({}, f.fog_parting)
                    self.assertEqual(center(*xy), list(f.players[1]['pos']))
                    self.assertNotIn('arrive', f.fog_stage_view(1))

    def test_nobody_is_taken_from_the_middle_of_the_wood(self):
        """A save from before the mist took anybody."""
        f = self.f
        f.flags[START] = '1'
        for i, xy in enumerate(((30, 20), (39, 24))):
            f.seen[i][ENTER] = 1
            self.put(i, xy)
        self.tick(3)
        self.assertEqual({}, f.fog_parting)
        self.assertEqual(center(30, 20), list(f.players[0]['pos']))

    def test_nothing_about_the_partner_reaches_the_client(self):
        f = self.f
        self.enter()
        for i in (0, 1):
            self.put(i, (20, 23))
        f.markers[1] = [WOODS, 20, 23]
        f.events[1] = [f.now, 'escaped', 'koffing', 1, 2, 3, 4, 5, 0]
        v = self.g.view(0)
        other = v['players'][1]
        self.assertEqual((-1, [0, 0], False, False),
                         (other['region'], other['pos'], other['moving'], other['battling']))
        self.assertIsNone(v['scene']['trip']['marks'][1])
        self.assertIsNone(v['scene']['events'][1])
        self.assertIsNone(v['scene']['lines'][1])
        self.assertIsNone(v['scene']['joinWild'])
        self.assertEqual(WOODS, v['players'][0]['region'])
        # The server's own position was not changed.
        self.assertEqual(WOODS, f.players[1]['region'])

    def test_no_joint_actions_while_apart(self):
        f = self.f
        self.enter()
        for cmd, value in (('duel', None), ('mark', None), ('share', None), ('meet', None)):
            f.act(0, cmd, value)
            self.assertEqual(fog.FAR, f.notices[0][1])
        self.assertIsNone(f.invite)
        self.assertIsNone(f.markers[0])
        # The friend fights a wild partner: not visible and cannot be joined.
        m = f.spawn(WOODS, center(20, 23), 'krabby')
        self.put(0, (20, 23))
        self.put(1, (21, 23))
        f.start(1, m)
        self.assertIsNone(f.nearby_wild_fight(0))
        self.assertFalse(self.g.view(0)['players'][1]['battling'])

    def test_each_seat_meets_one_side(self):
        f = self.f
        self.enter()
        self.assertEqual([LEAD, GRANNY], [f.goal(i)['id'] for i in (0, 1)])
        self.put(0, (20, 24))  # not beside it when the friend comes (Together)
        self.assertIn('小家伙们一出浓雾', self.look(1, LEAD)['text'])
        # while the other one is talking, walking to the same cell does not reach it
        self.assertIsNone(self.look(0, LEAD))
        self.shut(1)
        # with one meeting done, the other is left to the friend
        self.assertIsNone(self.look(1, GRANNY))
        self.assertEqual((fog.STRAYS[0], GRANNY), (f.goal(1)['id'], f.goal(0)['id']))
        self.assertNotIn(THIN, f.flags)
        self.assertTrue(self.hidden(0))
        self.assertIn('小青：「我去找它', self.look(0, GRANNY)['text'])
        self.tick()
        self.assertNotIn(THIN, f.flags)  # still listening, so the mist stays
        self.shut(0)
        self.assertIn(THIN, f.flags)
        self.assertFalse(self.hidden(0) or self.hidden(1))
        self.assertEqual([THIN_TALK]*2, [self.panel(i) for i in (0, 1)])

    def test_partner_who_never_comes_does_not_block(self):
        f = self.f
        self.put(1, (20, 20), LAKE)
        self.enter((0,))
        self.look(0, GRANNY)
        self.shut(0)
        self.tick(5)
        self.assertIsNone(self.panel(0))
        self.assertIsNone(self.look(0, LEAD))  # a door or a short dropout does not count
        self.tick(9)
        # Then the one who is here has the other talk as well.
        self.assertIn('林子中央', f.notices[0][1])
        self.assertEqual(LEAD, f.goal(0)['id'])
        self.assertIn('小家伙们一出浓雾', self.look(0, LEAD)['text'])
        self.shut(0)
        self.assertIn(THIN, f.flags)
        self.assertEqual((0, 0), f.fog_cast())
        # The friend comes later: visible at once, and able to talk as well.
        self.put(1, (10, 22))
        self.tick()
        self.assertFalse(self.hidden(0))

    def test_partner_leaves_or_drops_midway(self):
        for how in ('leave', 'offline'):
            with self.subTest(how):
                self.setUp()
                f = self.f
                self.enter()
                self.look(1, GRANNY)
                if how == 'leave':
                    self.put(1, (20, 20), LAKE)
                    self.assertFalse(self.hidden(0))  # in different zones there is nothing to hide
                else:
                    f.set_presence([False, True])
                self.look(0, LEAD)
                self.shut(0)
                self.assertIn(THIN, f.flags)
                f.set_presence([False, False])
                self.assertFalse(self.hidden(0) or self.hidden(1))

    def test_partner_back_within_grace_keeps_their_meeting(self):
        f = self.f
        self.enter()
        self.look(0, LEAD)
        self.shut(0)
        f.set_presence([False, True])
        self.tick(6)
        f.set_presence([False, False])
        self.tick(8)
        self.assertIsNone(self.panel(0))
        self.look(1, GRANNY)
        self.shut(1)
        self.assertIn(THIN, f.flags)

    def test_solo_hears_both_sides_in_turn(self):
        for first, words in ((LEAD, '听见我拿指甲敲两下梳背'), (GRANNY, '气都喘不匀')):
            with self.subTest(first):
                self.g = self.game(solo=True)
                f = self.f = self.g.field
                self.enter()
                self.assertTrue(self.hidden(0))
                self.assertFalse(f.companion_joins(0))
                self.look(0, first)
                self.shut(0)
                self.other_side()
                self.assertIn(words, f.actions(0)['text'])
                self.shut(0)
                self.assertFalse(self.hidden(0))
                self.assertGreater(dist(f.players[0]['pos'], f.players[1]['pos']), 4*24)  # she comes out of the mist
                self.reunion()
                self.assertLess(dist(f.players[0]['pos'], f.players[1]['pos']), 3.4*24)
                self.assertTrue(f.companion_joins(0))

    def test_wild_partners_do_not_pounce_during_the_story(self):
        f = self.f
        self.enter()
        m = f.spawn(WOODS, center(6, 24), 'koffing')
        for _ in range(3):
            self.tick()
            f.engage(0, m)
            self.assertIsNone(f.fights[0])


class Routes(Helpers):
    def test_reunion_is_heard_together_and_the_choice_is_shared(self):
        f = self.f
        self.part()
        self.put(1, (12, 22))
        self.look(0, BRIDGE)
        texts = [f.actions(i)['text'] for i in (0, 1)]
        self.assertEqual(texts[0], texts[1])
        self.assertIn('小岚：「她刚才连梳子都握不住了', texts[0])
        self.assertIn('小青：「再往里就是幼崽待的地方', texts[0])
        self.pick(1, DETOUR)
        self.assertEqual(DETOUR, f.flags[ROUTE])
        self.assertEqual([None, None], f.panel)
        self.assertEqual(PRINTS[0], f.goal(0)['id'])

    def test_one_alone_cannot_choose_for_both(self):
        f = self.f
        self.part()
        self.look(0, BRIDGE)
        f.act(0, 'resolve', [f.panel[0][1], STRAIGHT])
        self.assertNotIn(ROUTE, f.flags)
        self.look(0, BRIDGE)
        self.hold(STRAIGHT, DETOUR)
        self.assertNotIn(ROUTE, f.flags)
        self.assertEqual([BRIDGE, BRIDGE], [self.panel(i) for i in (0, 1)])
        self.hold(STRAIGHT)
        self.assertEqual(STRAIGHT, f.flags[ROUTE])
        # Keeping the way after all changes nothing.
        logs = [len(log) for log in f.log]
        self.look(0, BRIDGE)
        self.pick(0, 'change')
        self.hold('keep')
        self.assertEqual((STRAIGHT, [None, None]), (f.flags[ROUTE], f.panel))
        self.assertEqual(logs, [len(log) for log in f.log])

    def test_one_decides_while_the_friend_is_elsewhere(self):
        f = self.f
        self.part()
        self.put(1, (10, 10), Z('fog_harbor'))
        self.choose(DETOUR)
        self.look(0, BRIDGE)
        self.pick(0, 'change')
        self.pick(0, 'switch')
        self.assertEqual(STRAIGHT, f.flags[ROUTE])

    def test_route_can_change_until_it_is_locked(self):
        f = self.f
        self.part()
        self.choose(DETOUR)
        self.look(1, BRIDGE)
        self.pick(1, 'change')
        self.pick(1, 'switch')
        self.assertEqual(STRAIGHT, f.flags[ROUTE])
        self.look(0, LEAD)
        self.pick(0, 'change')
        self.pick(0, 'switch')
        self.look(0, PRINTS[0])
        self.pick(0, 'follow')
        self.assertEqual([], f.actions(0)['buttons'] if f.panel[0] else [])
        self.assertEqual([], self.look(0, BRIDGE)['buttons'])
        f.fog_choose(STRAIGHT)
        self.assertEqual(DETOUR, f.flags[ROUTE])

    def test_losing_allows_a_retry_or_the_other_way(self):
        f = self.f
        self.part()
        self.choose(STRAIGHT)
        self.fight('B')
        self.assertEqual(LEAD, self.panel(0))
        self.assertEqual(['coop', 'fight', 'change'], [c for c, _ in f.actions(0)['buttons']])
        self.pick(0, 'fight')
        self.assertIsNotNone(f.fights[0])
        # The friend cannot change the way during the battle.
        self.look(1, BRIDGE)
        self.assertEqual([], f.actions(1)['buttons'])
        f.finish_trial(f.fights[0], 'B')
        f.act(0, 'ok', None)
        self.pick(0, 'change')
        self.pick(0, 'switch')
        self.assertNotIn(WON, f.flags)
        self.assertEqual(PRINTS[0], f.goal(0)['id'])

    def test_retreat_changes_nothing(self):
        f = self.f
        self.part()
        self.choose(STRAIGHT)
        self.look(0, LEAD)
        self.pick(0, 'fight')
        f.finish_trial(f.fights[0], 'retreat')
        self.assertNotIn(WON, f.flags)
        self.assertEqual(LEAD, f.goal(0)['id'])

    def test_only_the_lead_fights_and_cannot_be_recruited(self):
        f = self.f
        self.part()
        self.choose(STRAIGHT)
        self.look(0, LEAD)
        self.pick(0, 'fight')
        trial = f.fights[0]
        self.assertEqual([['weezing']], [[m['species'] if 'species' in m else trial.foe['form'] for m in t]
                                         for t in trial.game.spec['parties'][1:]])
        self.assertEqual([0], trial.seats)
        f.finish_trial(trial, 'A')
        f.act(0, 'ok', None)
        self.shut(0)
        self.assertEqual([], self.look(0, LEAD)['buttons'])

    def test_straight_ending(self):
        f = self.f
        self.straight()
        text = f.actions(0)['text']
        self.assertIn('睡着了', text)
        self.assertIn('呼噜', text)
        self.assertNotIn('去世', text)
        self.assertEqual(STRAIGHT, f.flags[END])
        spot = f.nearest(0, BRIDGE)
        self.assertEqual((fog.KEEPER_LOOK, 'rest', 'hazefox'), (spot['trainer'], spot['pose'], spot['pet']))
        for i in (0, 1):
            self.shut(i)
        self.assertEqual('sleep', f.nearest(0, BRIDGE)['pose'])  # once the words are read
        self.tick(7)
        lead = f.nearest(0, LEAD)
        self.assertEqual(('', '年幼的瓦斯弹'), (lead['form'], lead['name']))
        self.assertEqual('left', lead['mood'])
        self.assertIn('空着', self.look(0, LEAD)['text'])
        # After both have left, the old woman takes the mist fox back to the society.
        for i in (0, 1):
            self.put(i, (20, 20), LAKE)
        self.tick()
        self.put(0, ENTRY)
        self.assertIsNone(f.nearest(0, BRIDGE))
        # On the next visit the smallest one stands in front.
        self.assertEqual('brave', f.nearest(0, LEAD)['mood'])
        self.assertIn('最小的那只', self.look(0, LEAD)['text'])

    def test_detour_ending(self):
        f = self.f
        self.detour()
        text = f.actions(0)['text']
        self.assertIn('已经去世了', text)
        self.assertIn('小青把梳子递了过去', text)
        self.assertEqual('gone', f.nearest(0, BRIDGE)['pose'])
        self.assertNotIn('tap', dict(f.actions(0)['buttons']))
        self.assertEqual(DETOUR, f.flags[END])
        self.assertNotIn(WON, f.flags)
        self.shut(0)
        for i in (0, 1):
            self.put(i, (20, 20), LAKE)
        self.tick()
        self.at(0, BRIDGE)
        spot = f.nearest(0, BRIDGE)
        self.assertEqual((None, 'hazefox', True), (spot.get('trainer'), spot['pet'], spot['known']))
        self.tick(fog.QUIET+.5)
        self.assertIn('下巴搁在你的鞋上', self.look(0, BRIDGE)['text'])
        self.look(0, BRIDGE)
        self.pick(0, 'tap')
        self.assertIn('抬起头', f.notices[0][1])
        lead = f.nearest(0, LEAD)
        self.assertEqual(('weezing', 'calm'), (lead['form'], lead['mood']))
        self.assertIn('认出了你', self.look(0, LEAD)['text'])

    def test_time_spent_never_changes_the_ending(self):
        self.part()
        self.choose(STRAIGHT)
        self.fight('B')
        self.shut(0)
        self.f.now += 100000
        self.fight('A')
        self.shut(0)
        self.f.now += 100000
        self.look(0, HOLLOW)
        self.pick(0, 'tap')
        self.shut(0)
        self.look(0, BRIDGE)
        self.assertEqual(STRAIGHT, self.f.flags[END])

    def test_fox_follows_whoever_is_in_the_woods(self):
        f = self.f
        self.part()
        self.choose(STRAIGHT)
        self.fight('A')
        self.shut(0)
        self.look(0, HOLLOW)
        self.pick(0, 'tap')
        self.shut(0)
        self.assertIn(['hazefox', 0], f.trip_story(1)['escorts'])
        # The one leading is far away: whoever is at the bridge waits, and nothing is settled.
        self.assertIn('等小青', self.look(1, BRIDGE)['text'])
        self.assertNotIn(END, f.flags)
        self.put(0, (20, 20), LAKE)
        self.assertIn(['hazefox', 1], f.trip_story(1)['escorts'])
        self.look(1, BRIDGE)
        self.assertEqual(STRAIGHT, f.flags[END])
        self.assertEqual([], f.trip_story(1)['escorts'])

    def test_ending_opens_for_both_and_settles_once(self):
        f = self.f
        self.part()
        self.choose(DETOUR)
        for k in PRINTS:
            self.look(1, k)
            self.pick(1, 'follow')
        tickets = []
        for i in (0, 1):
            tickets.append(self.look(i, DITCH)['ticket'])
        for i in (0, 1):
            f.act(i, 'resolve', [tickets[i], 'tap'])
        f.tick(.05)
        self.assertEqual('0', f.flags[FOX])
        # Both kneel beside it: brushing counts from either, and both panels move on together.
        self.assertEqual([GROOM, GROOM], [self.panel(i) for i in (0, 1)])
        self.pick(1, 'comb')
        self.assertEqual('1', f.flags[COMBED])
        self.assertEqual(f.actions(0)['text'], f.actions(1)['text'])
        self.shut(0)
        self.shut(1)
        self.at(1, BRIDGE)
        self.look(0, BRIDGE)
        self.assertEqual([ENDING, ENDING], [self.panel(i) for i in (0, 1)])
        self.look(1, BRIDGE)
        self.tick()
        self.assertEqual([1, 1], [log.count(fog.END_LOGS[DETOUR]) for log in f.log])


class PlayedOnce(Helpers):
    """What the first two players stumbled over."""
    def bring(self, far):
        f = self.f
        self.part()
        self.choose(DETOUR)
        f.flags.update({FOUND[0]: '1', FOUND[1]: '1', FOX: '1', COMBED: '3'})
        self.put(0, far)
        f.notices = [None, None]
        return f

    def test_the_ending_is_read_together_from_far_away_too(self):
        f = self.bring((26, 14))
        self.look(1, BRIDGE)
        self.tick()
        self.assertEqual([ENDING, ENDING], [self.panel(i) for i in (0, 1)])
        self.assertEqual(f.actions(0)['text'], f.actions(1)['text'])
        self.assertNotIn('去世', str(f.notices))

    def go_up_to_her(self, i):
        self.put(i, (9, 24))
        self.f.act(i, 'site', BRIDGE)

    def together_with_her(self, seats=(0, 1)):
        f = self.f
        self.assertEqual([ENDING]*len(seats), [self.panel(i) for i in seats])
        self.assertTrue(fits([*fog.HOME_CAST, *(f.hero_box(i) for i in seats)]), f.players)
        for i in seats:
            self.assertEqual(2, len(f.stage_view(i)['boxes']))
            x0, y0, x1, y1 = f.hero_box(i)  # without the name above the head
            self.assertFalse(any(meets((x0, y0+10, x1, y1), b) for b in fog.HOME_CAST), [p['pos'] for p in f.players])

    def test_all_are_in_the_picture_wherever_the_friend_was(self):
        for way in (DETOUR, STRAIGHT):
            for bringer in (0, 1):
                for far in ((26, 14), (44, 24), (52, 40), (20, 34), (11, 24)):
                    with self.subTest(way=way, bringer=bringer, far=far):
                        self.g = self.game()
                        f = self.f = self.g.field
                        self.part()
                        self.choose(way)
                        f.flags.update({FOUND[0]: '1', FOUND[1]: '1', WON: '1', FOX: str(bringer), COMBED: '3'})
                        self.put(1-bringer, far)
                        self.go_up_to_her(bringer)
                        self.tick(.5)
                        self.together_with_her()

    def test_the_partners_know_whom_to_keep_clear_of(self):
        """Told of nobody, a partner stepped behind its trainer, right to her side (web/world/aside.js)."""
        for solo in (False, True):
            with self.subTest(solo=solo):
                self.g = self.game(solo)
                f = self.f = self.g.field
                self.part()
                self.choose(DETOUR)
                f.flags.update({FOUND[0]: '1', FOUND[1]: '1', FOX: '0', COMBED: '3'})
                self.go_up_to_her(0)
                self.tick(.5)
                seats, fox = f.fog_seats(), center(8, 22)
                self.assertEqual([fox]*len(seats), [f.attention(i) for i in seats])
                for i in seats:
                    f.panel[i] = None
                    f.fog_quiet[i] = f.now+5
                self.assertEqual([fox]*len(seats), [f.attention(i) for i in seats])  # in the quiet
                for i in seats:
                    f.fog_quiet[i] = 0
                    f.panel[i] = ('word', 10**6)  # the news of the open road, still beside them
                self.assertEqual([fox]*len(seats), [f.attention(i) for i in seats])
                f.panel[0] = None
                self.assertIsNone(f.attention(0))
                f.panel[0] = ('word', 10**6)
                self.put(0, (30, 24))
                self.assertNotEqual(fox, f.attention(0))

    def test_the_ending_waits_for_the_menu_of_the_friend(self):
        f = self.bring((26, 14))
        f.act(0, 'here', ['menu', True])
        self.go_up_to_her(1)
        self.assertIn('忙完', str(f.notices[1]))  # the press is answered
        self.tick(1)
        self.assertNotIn(END, f.flags)
        self.assertIsNone(self.panel(1))
        f.act(0, 'here', ['menu', False])
        self.tick(1)
        self.together_with_her()

    def test_a_battle_that_begins_meanwhile_is_waited_for_too(self):
        f = self.bring((26, 14))
        f.act(0, 'here', ['menu', True])
        self.go_up_to_her(1)
        f.menus[0], f.results[0] = None, dict(outcome='victory', text='', title='')
        f.pressed_at[0] = f.now
        self.tick(2)
        self.assertNotIn(END, f.flags)
        f.results[0] = None
        self.tick(1)
        self.together_with_her()

    def test_whoever_comes_while_the_friend_reads_a_result_is_answered(self):
        f = self.bring((26, 14))
        f.results[0] = dict(outcome='victory', text='', title='')
        f.pressed_at[0] = f.now
        self.go_up_to_her(1)
        self.assertIsNone(self.panel(1))
        self.assertIn('忙完', str(f.notices[1]))
        f.results[0] = None
        self.tick(1)
        self.together_with_her()

    def test_weezing_goes_only_when_both_see_it(self):
        """It was gone from the map with the last blow, and came back to leave once more after the results."""
        f = self.f
        self.part()
        self.choose(STRAIGHT)
        self.put(1, (28, 20))
        self.look(0, LEAD)
        self.pick(0, 'coop')
        f.act(1, 'reply', [f.invite['ticket'], True])  # asked, also from right beside
        self.assertTrue(all(f.fights))
        f.finish_trial(f.fights[0], 'A')

        def there(i):
            s = next(s for s in f.trip_view(i)['spots'] if s['id'] == LEAD)
            return s['form'], s['mood'], s['label']
        guard = ('weezing', 'guard', '和双弹瓦斯说话')
        self.assertEqual([guard]*2, [there(i) for i in (0, 1)])
        f.act(0, 'ok', None)
        self.tick(8)
        self.assertEqual([None, None], [self.panel(i) for i in (0, 1)])
        self.assertEqual([guard]*2, [there(i) for i in (0, 1)])
        self.assertTrue(fog.UNDER_IT <= f.fog_walls(WOODS))
        self.at(0, LEAD)
        f.act(0, 'site', LEAD)
        self.assertIsNone(self.panel(0))  # its place is not empty yet, and whoever asks is answered
        self.assertIn('看完战果', str(f.notices[0]))
        f.act(1, 'ok', None)
        self.tick()
        self.assertEqual([FADE]*2, [self.panel(i) for i in (0, 1)])
        self.assertEqual(['fade']*2, [there(i)[1] for i in (0, 1)])
        self.assertEqual([fog.FADE_CAST]*2, [tuple(f.cast_of(i)[1]) for i in (0, 1)])  # all in one picture
        self.tick(8)
        self.assertEqual([('', 'left', '看看幼崽')]*2, [there(i) for i in (0, 1)])

    def test_nobody_waits_for_ever(self):
        f = self.bring((26, 14))
        f.act(0, 'here', ['menu', True])
        self.go_up_to_her(1)
        self.tick(1)
        self.assertNotEqual(ENDING, self.panel(1))  # it does wait for the friend in the menu
        for _ in range(70):
            f.pressed_at[0] = f.now
            f.act(0, 'here', ['menu', True])
            self.tick(1)
        self.assertEqual(ENDING, self.panel(1))

    def test_who_is_on_another_map_is_not_told_the_ending(self):
        f = self.bring((26, 14))
        self.put(0, (10, 10), LAKE)
        said = []
        with mock.patch.object(f, 'notice', side_effect=lambda i, text, *a, **k: said.append((i, text))):
            self.look(1, BRIDGE)
            self.tick()
        self.assertEqual(ENDING, self.panel(1))
        self.assertNotIn(fog.END_LOGS[DETOUR], [text for _, text in said])

    def test_the_usual_key_never_changes_the_way(self):
        for solo in (False, True):
            for way in (STRAIGHT, DETOUR):
                for key in (BRIDGE, LEAD):
                    if (way, key) == (STRAIGHT, LEAD):
                        continue  # there the first button is the battle
                    with self.subTest(solo=solo, way=way, key=key):
                        self.g = self.game(solo)
                        f = self.f = self.g.field
                        f.flags.update({START: '1', THIN: '1', HEARD[LEAD]: '0', HEARD[GRANNY]: '1', ROUTE: way})
                        self.put(1, (10, 24) if key == BRIDGE else (28, 20))
                        for row in f.seen:
                            row[ENTER] = 1
                        self.look(0, key)
                        for _ in range(4):  # the first button again and again
                            if not f.panel[0]:
                                break
                            f.pressed_at[1] = -999  # the friend lets the controller lie
                            f.act(0, 'resolve', [f.panel[0][1], f.actions(0)['buttons'][0][0]])
                            f.tick(.05)
                        self.assertEqual(way, f.flags[ROUTE])
                        self.look(0, key)
                        self.pick(0, 'change')
                        first, other = [c for c, _ in f.actions(0)['buttons']]
                        if not solo:  # the page of two shows them in this order, whatever the buttons say
                            self.assertEqual([first, other], f.joint_view(0)['cmds'])
                        self.hold(first) if not solo else self.pick(0, first)
                        self.assertEqual((way, None), (f.flags[ROUTE], f.panel[0]))
                        self.look(0, key)
                        self.pick(0, 'change')
                        self.pick(0, other)
                        self.assertEqual({STRAIGHT: DETOUR, DETOUR: STRAIGHT}[way], f.flags[ROUTE])


class WhereThingsAre(Helpers):
    def test_the_journal_follows_the_wheel_tracks_to_the_sea(self):
        for solo in (False, True):
            with self.subTest(solo=solo):
                self.g = self.game(solo)
                f = self.f = self.g.field
                f.flags.update({START: '1', THIN: '1', HEARD[LEAD]: '0', HEARD[GRANNY]: '1', ROUTE: DETOUR, FOUND[0]: '1',
                                FOUND[1]: '1', FOX: '0', COMBED: '3', END: DETOUR})
                for row in f.seen:
                    row[ENTER] = row[fog.TAG] = 1
                self.put(0, (45, 43))
                goal = f.travel_view(0)['goal']
                self.assertEqual(fog.BAY, goal['z'])
                # The road there leads over the bridge: the journal says why it points west.
                self.assertEqual(LAKE, GATES[WOODS][goal['via']]['to'])
                self.assertIn('过桥回湖边', goal['name'])
                f.visited[0].append(fog.BAY)
                self.assertNotEqual(fog.SEA, f.goal(0)['id'])

    def test_nobody_steps_on_the_fox_under_the_roots(self):
        f = self.f
        f.flags.update({START: '1', THIN: '1', HEARD[LEAD]: '0', HEARD[GRANNY]: '1', ROUTE: STRAIGHT, WON: '1'})
        self.put(0, (31, 28))
        self.put(1, (31, 29))
        self.assertIn((32, 27), f.fog_walls(WOODS))
        self.assertIsNotNone(self.look_from(0, (31, 28), HOLLOW))
        f.flags[FOX] = '0'
        self.assertNotIn((32, 27), f.fog_walls(WOODS))

    def test_the_fox_has_come_over_wherever_one_can_talk_to_it(self):
        web = Path(__file__).resolve().parents[1]/'web'/'fog_art.js'
        script = """
          const F=await import(%s)
          console.log(JSON.stringify([24,48,60,%d,140].map(d=>F.comesOver(d))))""" % (json.dumps(web.as_uri()), fog.BRIDGE_REACH)
        out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual('', out.stderr)
        self.assertEqual([1, 1, 1, 1, 0], json.loads(out.stdout))

    def look_from(self, i, xy, key):
        self.put(i, xy)
        self.f.act(i, 'site', key)
        return self.f.panel[i]

    def test_the_little_ones_are_seen_beside_weezing_from_every_side(self):
        web = Path(__file__).resolve().parents[1]/'web'
        script = """
          const F=await import(%s), res=[]
          for(let n=0;n<16;n++) for(const d of [36,48,60]) {
            const a=n*Math.PI/8, me=[Math.cos(a)*d,Math.sin(a)*d], young=[]; let big
            const art={imgs:{},glow(){},oval(){},rect(){},line(){},sprite:(id,x,y)=>id==='k'?young.push([x,y]):big=[x,y]}
            F.herd(art,{},{koffing:'k',weezing:'w'},0,0,me,'guard',false,3)
            res.push(young.length===4 && young.every(([x,y])=>Math.abs(x-big[0])>=20 && Math.abs(x-big[0])<=52 && y<=big[1]+4 && y>=big[1]-40)
              // Who stands beside it has none of them before the face: all are on the other side.
              && (Math.abs(me[0])<1.5*Math.abs(me[1]) || young.every(([x])=>(x-big[0])*me[0]<0))
              && young.every((p,i)=>young.every((q,j)=>i===j || Math.hypot(p[0]-q[0],p[1]-q[1])>=12)))
          }
          console.log(JSON.stringify(res))""" % json.dumps((web/'fog_art.js').as_uri())
        out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual('', out.stderr)
        self.assertNotIn(False, json.loads(out.stdout))


class FoundByEar(Helpers):
    """Playing alone: the companion is looked for by the bells."""
    def lost(self, first=LEAD):
        self.g = self.game(solo=True)
        f = self.f = self.g.field
        self.enter()
        self.look(0, first)
        self.shut(0)
        self.tick()
        return f

    def test_the_view_stays_until_the_bell_is_answered(self):
        for first in (LEAD, GRANNY):
            with self.subTest(first):
                f = self.lost(first)
                self.tick(20)
                self.assertIsNone(self.panel(0))
                self.assertNotIn(THIN, f.flags)
                self.assertIn('雾里有铃声', str(f.notices[0]))
                self.put(0, f.fog_call[1][1:])
                self.tick(3)
                self.assertEqual(ASIDE, self.panel(0))
                self.shut(0)
                self.reunion()
                self.assertIn('找到你了', f.actions(0)['text'])

    def test_ringing_back_answers_too(self):
        f = self.lost()
        self.tick(2)
        bell = next(b for b in fog.BELLS if b != f.fog_call[1])
        f.play_by[bell[0]] = 0, f.now
        self.tick(3)
        self.assertEqual(ASIDE, self.panel(0))

    def test_nobody_has_to_find_it(self):
        self.lost()
        self.tick(50)
        self.assertEqual(ASIDE, self.panel(0))


class SecondRound(Helpers):
    """What the second round of play found missing between losing each other and the choice."""
    def test_alone_the_goal_is_the_bell_of_the_companion(self):
        for first in (LEAD, GRANNY):
            with self.subTest(first):
                self.g = self.game(solo=True)
                f = self.f = self.g.field
                self.enter()
                self.look(0, first)
                self.shut(0)
                self.tick(1)
                goal, bell = f.travel_view(0)['goal'], f.fog_call[1]
                self.assertEqual(bell[1:], (goal['x'], goal['y']))
                self.assertIn('同伴', str(goal['name']))
                f.act(0, 'goal', None)
                self.assertTrue(f.paths[0])
                for _ in range(400):
                    self.tick(.1)
                    if self.panel(0):
                        break
                self.assertEqual(ASIDE, self.panel(0))
                self.assertLess(f.now-f.fog_call[0] if f.fog_call else 0, 40)  # found, not waited for

    def test_the_journal_does_not_tell_where_the_fox_is_before(self):
        f = self.f
        for key in (HOLLOW, DITCH):
            self.assertNotIn('狐', SPOTS[key]['name'])
            self.assertNotIn('陷', str(f.fog_goal_location(key)['name']))
            self.assertNotIn('树根下的雾面狐', str(f.fog_goal_location(key)['name']))

    def test_two_who_find_each_other_say_a_line_each_once(self):
        f = self.f
        self.part()
        self.put(0, (30, 22))
        self.put(1, (10, 22))
        self.tick(3)
        self.assertEqual([None, None], f.speech)
        self.put(1, (26, 22))  # each sees the other clearly from here
        heard = [set(), set()]
        for _ in range(120):
            self.tick(.1)
            for i in (0, 1):
                if f.speech[i]:
                    heard[i].add(str(f.speech[i][0]))
        self.assertEqual([1, 1], [len(h) for h in heard])
        self.assertEqual([None, None], [self.panel(i) for i in (0, 1)])  # and nobody is stopped for it
        self.put(1, (10, 22))
        self.tick(1)
        self.put(1, (31, 22))
        self.tick(2)
        self.assertEqual([None, None], f.speech)

    def test_the_talk_says_until_when_the_way_can_change(self):
        f = self.f
        self.part()
        self.choose(STRAIGHT)
        self.assertIn('改', str(self.look(0, LEAD)['text']))
        self.assertIn('change', dict(f.actions(0)['buttons']))
        self.shut(0)
        f.flags[ROUTE] = DETOUR
        self.assertIn('回头', str(self.look(0, PRINTS[0])['text']))


class Telling(Helpers):
    """It can be followed without reading: at most three lines at a time, the rest behind "talk
    more"; the goal and the mark above a head show the next step.
    """
    def test_no_beat_runs_longer_than_three_lines(self):
        for name, rows in vars(fog).items():
            if name.endswith(('_LINES', '_END')) or name == 'MORE':
                for part in rows.values() if isinstance(rows, dict) else [rows]:
                    self.assertLessEqual(len(part), 3, name)

    def test_extra_lines_are_optional(self):
        f = self.f
        self.enter()
        self.assertNotIn('林子砍开', self.look(0, LEAD)['text'])
        self.pick(0, 'more')
        a = f.actions(0)
        self.assertIn('林子砍开', a['text'])
        self.assertNotIn('more', dict(a['buttons']))
        self.assertNotIn(THIN, f.flags)
        self.look(1, GRANNY)
        self.shut(0)
        self.shut(1)
        for i in (0, 1):
            self.shut(i)
        self.look(0, BRIDGE)
        self.pick(0, 'more')
        self.assertIn('先回桥上看看她', f.actions(0)['text'])
        self.pick(0, DETOUR)  # after the extra lines the choice is still there
        self.assertEqual(DETOUR, f.flags[ROUTE])

    def test_an_ending_is_quiet(self):
        """Nothing to choose, no marks on the map; what else they say waits for a later visit."""
        for how in (self.straight, self.detour):
            with self.subTest(how.__name__):
                self.setUp()
                f = self.f
                how()
                self.tick()  # the page has to come before anybody can close it
                a = f.actions(0)
                self.assertEqual([], a['buttons'])
                self.assertGreater(a['hush'], 3)
                self.assertTrue(f.fog_stage_view(0)['hush'])
                for i in (0, 1):
                    if f.panel[i]:
                        self.shut(i)
                f.big_all('去沉船湾的路开了。')
                self.tick(1)
                self.assertTrue(f.fog_stage_view(0)['hush'])
                self.assertEqual([None, None], f.panel)  # news waits until the quiet is over
                self.tick(fog.QUIET+.5)
                self.assertNotIn('hush', f.fog_stage_view(0))
                self.assertEqual(['word', 'word'], [self.panel(i) for i in (0, 1)])
                while any(f.panel):
                    for i in (0, 1):
                        if f.panel[i]:
                            self.shut(i)
                self.look(0, BRIDGE)
                self.assertNotIn('more', dict(f.actions(0)['buttons']))
                self.assertGreater(len(f.actions(0)['dialogue']), 1)

    def test_marks_and_goals_say_what_to_do(self):
        f = self.f
        self.enter()
        call = lambda i, k: next(s for s in f.trip_view(i)['spots'] if s['id'] == k)['call']
        self.assertTrue(call(0, LEAD))
        self.assertTrue(call(1, GRANNY))
        self.assertIn('嗡嗡', f.goal(0)['name'])  # nobody has met Weezing yet
        self.look(0, LEAD)
        self.shut(0)
        self.assertIn('小瓦斯弹', f.goal(0)['name'])
        self.look(1, GRANNY)
        self.shut(1)
        self.at(0, BRIDGE)
        self.assertTrue(call(0, BRIDGE))
        self.assertIn('走哪条路', f.goal(0)['name'])
        self.choose(STRAIGHT)
        self.assertIn('挑战', f.goal(0)['name'])

    def test_combing_is_optional_and_saved_progress_is_bounded(self):
        f = self.f
        self.part()
        self.choose(DETOUR)
        for k in PRINTS:
            self.look(0, k)
            self.pick(0, 'follow')
        self.look(0, DITCH)
        self.pick(0, 'tap')
        self.shut(0)  # not brushed even once
        self.assertNotIn(COMBED, f.flags)
        f.flags[COMBED] = 'many'
        self.assertEqual(fog.TANGLES, f.trip_view(0)['fox']['left'])
        self.look(0, BRIDGE)
        self.assertEqual(DETOUR, f.flags[END])

    def test_cards_come_from_flags_that_exist(self):
        known = {v for k, v in vars(fog).items() if k.isupper() and isinstance(v, str)} | set(HEARD.values())
        for key, card in fog.CARDS.items():
            self.assertEqual({'name', 'look', 'zone', 'line', 'moments'}, set(card), key)
            Z(card['zone'])
            for row in card['moments']:
                self.assertIn(len(row), (2, 3), key)
                self.assertIn(row[0], known, key)
        self.detour()
        got = [r[-1] for r in fog.CARDS['fog_hazefox']['moments']
               if (self.f.flags.get(r[0]) == r[1] if len(r) == 3 else r[0] in self.f.flags)]
        self.assertEqual(3, len(got))


class Host(Helpers):
    """Held days: only the ending in which the old woman has died changes the host."""
    def hall(self, i=0):
        self.at(i, 'hall_keeper')
        self.f.act(i, 'site', 'hall_keeper')
        return self.f.actions(i)

    def give(self, i=0, balls=7):
        self.f.life.bags[i]['balls'] = balls
        self.hall(i)
        self.pick(i, 'handover')

    def assertHost(self, name, i=0):
        a = self.hall(i)
        other = '槐叔' if name == '栖婆婆' else '栖婆婆坐'
        self.assertEqual(name, a['title'])
        self.assertIn(name, a['text'])
        self.assertNotIn(other, a['text'])
        spot = next(s for s in self.f.trip_view(i)['spots'] if s['id'] == 'hall_keeper')
        self.assertEqual((name, '和%s说话' % name), (spot['name'], spot['label']))
        return a

    def test_granny_hosts_before_and_during_the_story(self):
        a = self.assertHost('栖婆婆')
        self.assertIn(chapter4.KEEPER, a['text'])
        self.assertNotIn('雾面狐', a['text'])
        self.part()
        self.assertIn(chapter4.KEEPER, self.assertHost('栖婆婆')['text'])

    def test_granny_hosts_after_the_straight_route_with_the_fox(self):
        self.straight()
        a = self.assertHost('栖婆婆')
        self.assertIn('雾面狐趴在她脚边', a['text'])
        self.assertEqual('hazefox', self.f.nearest(0, 'hall_keeper')['pet'])
        self.assertFalse(self.f.ch4_goal_done(0, 'hall_keeper'))

    def test_new_host_after_the_detour(self):
        f = self.f
        self.detour()
        self.assertIn('栖婆婆的字', self.assertHost('槐叔')['text'])
        self.give()
        self.assertEqual(7, f.ch4['hold'][0]['balls'])
        self.hall()
        self.pick(0, 'cancel')
        self.assertEqual(7, f.life.bags[0]['balls'])
        self.assertIn('槐叔把精灵球还给你', f.notices[0][1])

    def test_new_host_returns_balls_granny_was_holding(self):
        f = self.f
        self.part()  # balls handed in after the story began: the story goes on
        self.give()
        self.choose(DETOUR)
        for k in PRINTS:
            self.look(0, k)
            self.pick(0, 'follow')
        self.look(0, DITCH)
        self.pick(0, 'tap')
        self.look(0, BRIDGE)
        self.assertEqual(DETOUR, f.flags[END])
        a = self.assertHost('槐叔')
        self.assertIn('写着你名字的那一格', a['text'])
        self.pick(0, 'cancel')
        self.assertEqual(7, f.life.bags[0]['balls'])
        self.assertEqual(0, f.ch4['hold'][0]['balls'])

    def test_finished_with_granny_then_the_detour(self):
        for result in ('victory', 'loss', 'draw'):
            with self.subTest(result):
                self.setUp()
                self.f.ch4['hold'][0].update(state='done', result=result)
                self.assertHost('栖婆婆')
                self.detour()
                self.assertIn('都是栖婆婆一笔一笔写的', self.assertHost('槐叔')['text'])

    @mock.patch.object(Field, 'roadworks', frozenset())
    def test_story_waits_for_a_running_chase(self):
        f = self.f
        self.give()
        f.seen[0]['fog_gym'] = '胜利'
        self.put(0, ENTRY)
        self.put(1, (20, 20), LAKE)
        self.tick()
        self.assertNotIn(START, f.flags)
        self.assertEqual('chase_a0', f.goal(0)['id'])
        f.ch4_finish_hold(0, 'done', 'victory')
        self.tick()
        self.assertIn(START, f.flags)

    @mock.patch.object(Field, 'roadworks', frozenset())
    def test_swarm_still_works_after_either_ending(self):
        for route in (STRAIGHT, DETOUR):
            with self.subTest(route):
                self.setUp()
                f = self.f
                getattr(self, route)()
                f.panel = [None, None]
                self.assertIn(chapter4.SWARM_AFTER[route], self.look(0, 'fog_swarm')['text'])
                self.give()
                for k in chapter4.MARKS[0]:
                    self.look(0, k)
                    self.pick(0, 'follow')
                self.assertIn(chapter4.SWARM_AFTER[route], self.look(0, 'fog_swarm')['text'])
                f.set_presence([False, True])
                self.pick(0, 'volunteer')
                self.assertEqual('fog_swarm', f.fights[0].site['id'])
                f.finish_trial(f.fights[0], 'A')
                self.assertEqual(7, f.life.bags[0]['balls'])


class Goals(Helpers):
    def test_the_woods_come_right_after_lapras(self):
        f = self.f
        self.put(0, (20, 20), LAKE)
        goal = f.view(0)['goal']
        self.assertEqual((ENTER, WOODS), (goal['id'], goal['z']))
        self.assertEqual(WOODS, GATES[LAKE][goal['via']]['to'])
        # In the zones of another chapter that chapter's goal comes first.
        self.put(0, (30, 20), Z('maple_wood'))
        self.assertNotEqual(WOODS, f.goal(0)['z'])
        self.enter((0,))
        self.assertEqual(LEAD, f.goal(0)['id'])

    def test_after_the_ending_the_road_goes_on(self):
        f = self.f
        self.straight()
        self.assertNotIn(f.goal(0)['id'], fog.STORY)
        self.put(0, (20, 20), LAKE)
        self.assertNotIn(f.goal(0)['id'], fog.STORY)

    def test_the_view_shows_the_other_side_while_it_is_told(self):
        """In solo play "the other side" moves the camera to the companion: the place is given,
        and the person there is visible.
        """
        f = self.f
        for mine, other in ((LEAD, GRANNY), (GRANNY, LEAD)):
            f.fog_met = lambda i, k=mine: k
            f.players[0]['region'] = WOODS
            f.panel[0] = None
            self.assertNotIn('aside', f.fog_view(0))
            f.panel[0] = (fog.ASIDE, 1)
            self.assertEqual([SPOTS[other]['x'], SPOTS[other]['y']], f.fog_view(0)['aside'])
            self.assertTrue(f.fog_seat_visible(0, other))

    def test_every_step_has_a_reachable_goal(self):
        from test_layout import reachable
        cells = reachable(WOODS)
        for k in fog.SPOT_KEYS:
            self.assertIn((SPOTS[k]['x'], SPOTS[k]['y']), cells, k)

    def test_worlds_without_the_new_opening_are_untouched(self):
        f = self.f
        f.tide_story['active'] = False
        self.enter()
        self.assertNotIn(START, f.flags)
        self.assertFalse(any(s['id'] in fog.SPOT_KEYS for s in f.spots_for(0, WOODS)))
        self.assertNotEqual(ENTER, f.goal(0)['id'])


class Saves(Helpers):
    def test_old_saves_start_on_the_next_visit(self):
        def past():
            for i in (0, 1):
                self.f.visited[i] += [WOODS, Z('fog_harbor')]
                self.f.seen[i]['fog_gym'] = '胜利'
                self.f.ch4['hold'][i].update(state='done', result='victory')
                self.put(i, (20, 20), LAKE)
        f = self.reload(past)
        self.assertNotIn(START, f.flags)
        self.enter()
        self.assertIn(START, f.flags)
        self.assertTrue(f.fog_apart())

    def test_old_save_gets_its_balls_back_while_the_road_is_shut(self):
        """The road to the homing society is still closed: balls handed in come back on loading,
        and it does not count as a held day.
        """
        def chasing():
            self.f.life.bags[0]['balls'] = 2
            self.f.ch4['hold'][0].update(state='chasing', balls=9, until=self.f.now+900, marks=['chase_a0'])
        f = self.reload(chasing)
        self.assertEqual(11, f.life.bags[0]['balls'])
        self.assertFalse(f.ch4_holding(0))
        self.assertFalse([s for s in SPOTS.values() if s['id'] in chapter4.ALL_MARKS and f.visible_spot(s)])

    @mock.patch.object(Field, 'roadworks', frozenset())
    def test_old_save_in_the_middle_of_the_chase(self):
        def chasing():
            self.put(0, (20, 20))
            self.put(1, (22, 20))
            self.f.seen[0]['fog_gym'] = '胜利'
            self.f.life.bags[0]['balls'] = 0
            self.f.ch4['hold'][0].update(state='chasing', balls=9, until=self.f.now+900, marks=['chase_a0'])
        f = self.reload(chasing)
        self.tick()
        self.assertNotIn(START, f.flags)
        self.assertEqual('chase_a1', f.goal(0)['id'])
        self.look(0, 'chase_a1')
        self.pick(0, 'follow')
        self.look(0, 'fog_swarm')
        f.set_presence([False, True])
        self.pick(0, 'volunteer')
        f.finish_trial(f.fights[0], 'A')
        f.set_presence([False, False])
        f.act(0, 'ok', None)
        self.assertEqual(9, f.life.bags[0]['balls'])
        self.tick()
        self.assertIn(START, f.flags)

    def test_reload_at_every_stage(self):
        def met():
            self.enter()
            self.look(0, LEAD)
        f = self.reload(met)
        self.tick()
        self.assertTrue(f.fog_apart())
        self.assertIsNone(self.look(0, GRANNY))
        self.look(1, GRANNY)
        self.shut(1)
        self.assertIn(THIN, f.flags)

        def heard():
            self.enter()
            for i, k in enumerate(HEARD):
                self.look(i, k)
        # leaving in the middle of a meeting: both count as done, and the mist is gone after
        # loading
        f = self.reload(heard)
        self.assertNotIn(THIN, f.flags)
        self.tick()
        self.assertIn(THIN, f.flags)

        def found():
            self.part()
            self.choose(DETOUR)
            self.look(0, PRINTS[0])
            self.pick(0, 'follow')
        f = self.reload(found)
        self.assertEqual(PRINTS[1], f.goal(0)['id'])
        self.assertTrue(f.fog_locked())

    def test_endings_survive_reload(self):
        for route, name in ((STRAIGHT, '栖婆婆'), (DETOUR, '槐叔')):
            with self.subTest(route):
                f = self.reload(getattr(self, route))
                self.assertEqual(route, f.flags[END])
                self.assertEqual(name, f.ch4_host()['name'])
                self.put(0, ENTRY)
                self.assertEqual(route == DETOUR, f.nearest(0, BRIDGE) is not None)

    @mock.patch.object(Field, 'roadworks', frozenset())
    def test_held_balls_come_back_after_a_reload_with_the_new_host(self):
        def held():
            self.detour()
            self.f.life.bags[0]['balls'] = 0
            self.f.ch4['hold'][0].update(state='chasing', balls=6, until=self.f.now+900)
        f = self.reload(held)
        self.assertEqual('槐叔', self.look(0, 'hall_keeper')['title'])
        self.pick(0, 'cancel')
        self.assertEqual(6, f.life.bags[0]['balls'])

    def test_bad_flags_do_not_break_anything(self):
        def bad():
            self.f.flags.update({START: '1', THIN: '1', ROUTE: 'up', END: 'x', HEARD[LEAD]: 'q', FOX: None})
            self.enter()
        f = self.reload(bad)
        self.tick()
        self.assertIsNone(f.fog_route())
        for i in (0, 1):
            self.g.view(i)


WEB = Path(__file__).parents[1] / 'web'


@unittest.skipUnless(shutil.which('node'), 'needs node')
class Together(Helpers):
    """What the third round of play found."""
    def test_nobody_vanishes_before_a_trainer_who_has_had_no_talk(self):
        """One who has waited long may have the other talk as well: she was gone then for the friend beside her."""
        for mine, hers in ((LEAD, GRANNY), (GRANNY, LEAD)):
            with self.subTest(first=mine):
                self.g = self.game()
                f = self.f = self.g.field
                self.enter()
                self.look(0, mine)
                self.shut(0)
                self.at(1, hers)
                f.fog_going[0] = True
                shown = lambda: hers in [s['id'] for s in f.trip_view(1)['spots']]
                self.assertTrue(shown())
                self.look(0, hers)
                self.assertEqual({HEARD[mine]: '0', HEARD[hers]: '0'}, {k: f.flags[k] for k in HEARD.values()})
                self.assertTrue(shown())
                f.act(1, 'site', hers)  # and the friend may listen, too
                self.assertEqual(hers, self.panel(1))
                self.assertEqual('0', f.flags[HEARD[hers]])
                self.shut(0)
                self.assertNotIn(THIN, f.flags)  # while the friend still reads
                self.shut(1)
                self.tick(1)
                self.assertIn(THIN, f.flags)

    def meet_again(self, asleep=(), back=()):
        """Beside each other for the first time since they lost each other. Whoever is asleep has not pressed anything
        for long; whoever is back was offline just now. Returns what was said, by whom, and at which moment."""
        self.g = self.game(False)
        f = self.f = self.g.field
        self.part()
        f.now += 1000
        for i in (0, 1):
            self.put(i, (34+i, 26))
            f.panel[i] = None
        f.flags.pop(fog_apart.AGAIN_SEEN, None)
        f.unread = [[], []]
        f.set_presence([i in back for i in (0, 1)])
        return self.listen(8, asleep, back)

    def listen(self, seconds, asleep=(), back=()):
        f, said = self.f, []
        for n in range(round(seconds/.1)):
            if n == 20 and back:
                f.set_presence([False, False])
            for i in (0, 1):
                f.pressed_at[i] = f.now-200 if i in asleep else f.now
            f.tick(.1)
            for i, row in enumerate(f.speech):
                if row and str(row[0]) in map(str, fog_apart.AGAIN_HERE) and (i, str(row[0])) not in said:
                    said.append((i, str(row[0])))
        return said

    def test_meeting_again_waits_for_whoever_sleeps(self):
        """With the first seat asleep the room broke down and closed: its line was said by the other one."""
        lines = [str(row) for row in fog_apart.AGAIN_HERE]
        self.assertEqual([(0, lines[0]), (1, lines[1])], self.meet_again())
        for asleep, back in (((0,), ()), ((1,), ()), ((0, 1), ()), ((0,), (1,)), ((1,), (0,)), ((1,), (1,)), ((), (1,))):
            with self.subTest(asleep=asleep, back=back):
                said = self.meet_again(asleep, back)
                if asleep:
                    self.assertEqual([], said)
                    self.assertNotIn(fog_apart.AGAIN_SEEN, self.f.flags)
                    said = self.listen(8)  # they take the controller again
                self.assertEqual([(0, lines[0]), (1, lines[1])], said)

    def test_an_answer_is_not_said_by_the_same_one(self):
        self.meet_again((0,))
        said = self.listen(.3)
        self.assertEqual(1, len(said))
        self.assertEqual([], [row for row in self.listen(8, (1,)) if row[1] != said[0][1]])

    def test_nobody_answers_themselves_on_the_quiet_day(self):
        for asleep in (0, 1):
            with self.subTest(asleep=asleep):
                f, said = self.after_her_death(), []
                f.speech = [None, None]
                f.fog_soft = f.now, 0
                for _ in range(300):
                    f.pressed_at = [f.now-200 if i == asleep else f.now for i in (0, 1)]
                    f.tick(.1)
                    said += [str(row[0]) for row in f.speech if row]
                self.assertEqual([], said)

    def after_her_death(self, solo=False, hour=15):
        self.g = self.game(solo)
        f = self.f = self.g.field
        self.part()
        f.life.offset += ((hour-f.life.hour(f.now)) % 24)*HOUR
        f.flags.update({ROUTE: DETOUR, FOUND[0]: '1', FOUND[1]: '1', FOX: '0', COMBED: '3'})
        self.put(0, (9, 24))
        self.put(1, (11, 24))
        self.look(0, BRIDGE)
        self.assertEqual(ENDING, self.panel(0))
        for _ in range(20):
            for i in (0, 1):
                if f.panel[i]:
                    self.shut(i)
            self.tick(1)
        return f

    def test_no_jokes_for_the_rest_of_that_day(self):
        """Three seconds after her death the companion played a guessing game about her new Psyduck."""
        for solo in (True, False):
            for hour, steps, until in ((15, 900, 14.5), (4, 300, 4.2)):  # in the small hours the next sunrise is too near
                with self.subTest(solo=solo, hour=hour):
                    f = self.after_her_death(solo, hour)
                    f.mate_news = [['caught', 'psyduck', 'psyduck', -999]]
                    f.bond_event('won', 0)
                    f.banter_from = f.news_from = f.news_next = 0
                    said = set()
                    for z, at in ((WOODS, (12, 24)), (LAKE, (20, 20))):  # wherever they go
                        for i in (0, 1):
                            self.put(i, (at[0]+i, at[1]), z)
                        for _ in range(steps):
                            self.tick(.1)
                            said |= {str(row[0]) for row in f.speech if row}
                        self.assertTrue(f.bond_hush())
                        self.assertIsNone(f.offer)
                    self.assertLessEqual(said, set(fog.WALK_SOFTLY))
                    self.assertTrue(f.mourning(WOODS) or hour == 4)  # the shared one, which is saved
                    self.assertTrue(f.fog_mourns())
                    f.life.offset += until*HOUR-180
                    self.assertTrue(f.fog_mourns())
                    f.life.offset += HOUR
                    self.assertFalse(f.fog_mourns())
                    self.assertFalse(f.bond_hush())

    def test_no_small_talk_at_her_place_on_the_day_after(self):
        """There "I thought something was different" was about a creature that had grown, but sounded like her."""
        for solo in (True, False):
            with self.subTest(solo=solo):
                f = self.after_her_death(solo)
                self.assertEqual([True, True], [self.g.view(i)['quiet'] for i in (0, 1)])
                f.life.offset += 17*HOUR  # eight in the morning
                self.tick()
                self.assertFalse(self.g.view(0)['quiet'])
                here = lambda x: [self.put(i, (x+i, 24)) for i in (0, 1)] and f.bond_hush()
                self.assertTrue(here(9))
                f.mate_news = [['grew', 'charmander', 'charmeleon', -999]]
                f.banter_from = f.news_from = f.news_next = 0
                for _ in range(600):
                    self.tick(.1)
                    self.assertEqual([None, None], f.speech)
                self.assertFalse(here(30))  # further on they talk as always
                f.life.offset += 24*HOUR
                self.assertFalse(here(9))  # and from the next day also here

    def test_she_is_gone_on_the_first_morning(self):
        def there():
            s = next(s for s in f.trip_view(0)['spots'] if s['id'] == BRIDGE)
            return s.get('pose'), s.get('pet')
        f = self.after_her_death()
        self.assertEqual(('gone', 'hazefox'), there())
        f.life.offset += 6*HOUR  # the evening of the same day
        self.tick()
        self.assertEqual(('gone', 'hazefox'), there())
        f.life.offset += 11*HOUR  # slept until eight, close by
        self.tick()
        self.assertEqual((None, 'hazefox'), there())  # the fox stays, beside the comb
        # Whoever is awake beside her never sees her vanish.
        f = self.after_her_death()
        hour = f.life.offset
        while f.egg_morning() == f.fog_night[0]:
            f.life.offset += HOUR/4
            self.tick(.1)
        self.assertEqual('gone', there()[0])
        self.assertLess(hour, f.life.offset)
        for i in (0, 1):
            self.put(i, (40+i, 24))
        self.tick()
        self.assertIsNone(there()[0])

    def test_the_folk_of_the_woods_speak_of_her(self):
        from stories import fog_folk
        f = self.after_her_death()
        words = lambda key: f.actions(0)['text'] if self.look(0, key) else None
        for key in fog_folk.FOLK:
            f.fog_posts[key] = f.fog_post(key) if f.fog_post(key)[0] else ((20, 7), 'noon')
        heard = {}
        for key in fog_folk.FOLK:
            f.panel[0] = (key, 5000+len(heard))
            heard[key] = str(f.actions(0)['text'])
            self.assertIn(fog_folk.QUIET[key], heard[key])
        f.panel[0] = None
        f.life.offset += 24*HOUR
        f.fog_stay = False
        for n, key in enumerate(fog_folk.FOLK):
            f.panel[0] = (key, 6000+n)
            self.assertIn(fog_folk.FAREWELL[key], str(f.actions(0)['text']))

    def test_weezing_is_brief_the_second_time(self):
        """After a lost battle its three pages began again by themselves."""
        f = self.f
        self.part()
        self.choose(STRAIGHT)
        self.look(0, LEAD)
        full = str(f.actions(0)['text'])
        self.assertIn('不能再改走别的路', full)
        f.act(0, 'heard', [f.panel[0][1], len(full.split('\n'))-1])
        f.at_end[0] = (f.panel[0][1], ('fog_guard',))
        self.pick(0, 'fight')
        f.finish_trial(f.fights[0], 'B')
        f.act(0, 'ok', None)
        self.tick()
        self.assertEqual(LEAD, self.panel(0))
        self.assertEqual(1, len(str(f.actions(0)['text']).split('\n')))
        self.assertIn('fight', dict(f.actions(0)['buttons']))

    def test_it_stands_up_once_its_fur_is_combed(self):
        f = self.f
        self.part()
        self.choose(DETOUR)
        f.flags.update({FOUND[0]: '1', FOUND[1]: '1'})
        self.look(0, DITCH)
        self.pick(0, 'tap')
        for left in (3, 2, 1):
            self.assertEqual((left, False), (f.trip_view(0)['fox']['left'], f.trip_view(0)['fox']['up']))
            self.pick(0, 'comb')
        self.assertEqual([True]*2, [f.trip_view(i)['fox']['up'] for i in (0, 1)])  # on both screens
        self.shut(0)
        if f.panel[1]:
            self.shut(1)
        self.assertTrue(f.trip_view(0)['fox']['up'])  # and it waits so until they go
        self.put(0, (20, 24))
        self.assertFalse(f.trip_view(0)['fox']['up'])


class Client(unittest.TestCase):
    @unittest.skipUnless(shutil.which('node'), 'needs Node')
    def test_the_fox_comes_nearer_with_each_stroke(self):
        """The words say so: half a step, the chin on the shoe, on its feet. Its head is beside the trainer until then."""
        code = '''
const F = await import('%s')
const out = []
for (const from of [-60, 60]) for (const [left, up] of [[3, false], [2, false], [1, false], [0, true], [0, false]]) {
  const at = [500 + from, 300], calls = [], none = () => {}
  let s
  const c = new Proxy({}, { get: (_, k) => k === 'translate' ? (x, y) => calls.push(['lies', x, y]) : none, set: () => true })
  const art = new Proxy({}, { get: (_, k) => k === 'sprite' ? (id, x, y, face, anim) => calls.push(['stands', x, y, face, anim]) : k === 'bake' ? () => ({}) : none })
  for (let k = 0; k < 90; k++) {
    s = F.heel(from > 0 ? 1 : 0, at, [500, 300], false, 100 * out.length + k * .033)
    calls.length = 0
    F.followFox(art, c, 1, s, { left, up, stroke: false }, 100 * out.length + k * .033)
  }
  const [how, x, y, face, anim] = calls[0]
  out.push([how, Math.round(Math.abs(x - 500)), Math.sign(x - 500) === Math.sign(from), s.y > 300, face, anim])
}
console.log(JSON.stringify(out))
''' % (WEB/'fog_art.js').as_uri()
        out = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True)
        self.assertEqual(0, out.returncode, out.stderr[-1500:])
        rows = json.loads(out.stdout)
        for side in (rows[:5], rows[5:]):
            far, near, chin, up, after = side
            self.assertTrue(all(r[2] and r[3] for r in side), side)  # on its own side, and before the trainer
            self.assertEqual(['lies']*3+['stands', 'lies'], [r[0] for r in side])
            self.assertGreaterEqual(far[1]-near[1], 6)
            self.assertGreaterEqual(near[1]-chin[1], 6)
            self.assertEqual(chin[1], after[1])
            self.assertEqual('Idle', up[5])
        self.assertEqual([6, 2], [rows[3][4], rows[8][4]])  # it looks at the trainer

    def js(self, body):
        head = ''.join('const %s=await import(%s);' % (n, json.dumps((WEB / f).as_uri()))
                       for n, f in (('talk', 'talk.js'), ('world', 'world.js'), ('music', 'story_music.js')))
        r = subprocess.run(['node', '--input-type=module', '-e', head+body], capture_output=True, text=True, timeout=30)
        self.assertEqual(0, r.returncode, r.stderr[-800:])
        return json.loads(r.stdout)

    def test_shared_choices_close_the_other_dialog(self):
        got = self.js("""console.log(JSON.stringify([['fog_bridge','straight'],['fog_bridge','detour'],['fog_print0','follow'],
          ['fog_ditch','tap'],['fog_bridge','more'],['fog_lead','fight'],['fog_enter','dismiss']].map(a=>talk.partnerMove(...a))))""")
        self.assertEqual(['close', 'close', 'close', '', 'same', '', 'same'], got)

    def test_pictures_for_everyone_in_the_story(self):
        got = self.js("""console.log(JSON.stringify(world.storyForms({spots:[{id:'a',form:'weezing',young:true},{id:'b',trainer:9,pet:'hazefox'}],
          escorts:[['@12',0],['hazefox',1]]})))""")
        self.assertEqual({'weezing', 'koffing', 'hazefox'}, set(got))
        self.assertNotIn('@12', got)

    def test_every_look_of_the_places_draws(self):
        """Draw every appearance on a fake canvas: a missing variable or sprite raises here."""
        got = self.js("""const life=await import(%s);
          const out={}, log=[]
          const c=new Proxy({},{get:(o,k)=>k in o?o[k]:k==='createRadialGradient'?()=>({addColorStop(){}}):()=>{},set:(o,k,v)=>(o[k]=v,true)})
          const ids=new Proxy({},{get:(o,k)=>'wild_'+String(k)})
          const art={imgs:{},hero:(l)=>log.push('@'+l),sprite:k=>log.push(k),dressed:x=>x,figure:l=>log.push('@'+l),bake:(w,h,f)=>{f(c);const n=w+'x'+h;return {n}}}
          for(const k of ['rect','oval','line','glow'])art[k]=()=>log.push(k)
          const view={x:0,y:0,w:1200,h:1200}
          const spots={lead:{id:'fog_lead',kind:'boss',form:'weezing',young:true,mood:'guard'},young:{id:'fog_lead',kind:'story',form:'',young:true,mood:'left'},
            calm:{id:'fog_lead',kind:'story',form:'weezing',young:true,mood:'calm'},brave:{id:'fog_lead',kind:'story',form:'',young:true,mood:'brave'},
            granny:{id:'fog_granny',kind:'story',form:'',trainer:9,pose:'stand',tool:true,call:true},rest:{id:'fog_bridge',kind:'story',form:'',trainer:9,pose:'rest'},
            sleep:{id:'fog_bridge',kind:'story',form:'',trainer:9,pose:'sleep',pet:'hazefox'},gone:{id:'fog_bridge',kind:'story',form:'',trainer:9,pose:'gone',pet:'hazefox'},
            fox:{id:'fog_bridge',kind:'story',form:'',pet:'hazefox',known:true},
            print:{id:'fog_print0',kind:'story',form:'',angle:1.2,call:true},ditch:{id:'fog_ditch',kind:'story',form:'hazefox'},hollow:{id:'fog_hollow',kind:'story',form:'hazefox'},
            hall:{id:'hall_keeper',kind:'story',form:'',trainer:9,pose:'stand',tool:true,pet:'hazefox'},host:{id:'hall_keeper',kind:'story',form:'',trainer:8}}
          for(const [name,s] of Object.entries(spots)){
            const objects=[];log.length=0
            life.landmarks(art,c,objects,{spots:[{...s,x:20,y:20}],marks:[],story:{}},view,[500,500],1,ids)
            for(const [,draw] of objects)draw()
            out[name]=[...new Set(log)].filter(x=>x[0]==='@'||x.startsWith('wild_')).sort()
          }
          life.configure({zones:[]})
          for(const fog of [0,1,2])life.weather(art,c,{fog,sky:'晴',marks:[],spots:[{id:'fog_lead',x:20,y:20}]},0,view,1,ids)
          console.log(JSON.stringify(out))""" % json.dumps((WEB / 'life.js').as_uri()))
        both, young = ['wild_koffing', 'wild_weezing'], ['wild_koffing']
        self.assertEqual(dict(lead=both, young=young, calm=both, brave=young, granny=['@9'], rest=['@9'], sleep=['@9'], gone=['@9'],
                              fox=[], print=[], ditch=[], hollow=[], hall=['@9'], host=['@8']), got)

    def test_buttons_do_not_double_the_verb(self):
        got = self.js("""const {spotPrompt}=await import(%s)
          console.log(JSON.stringify(['和栖婆婆说话','看看脚印','查看足迹','去营地看看','废网','和阿禾的妈妈说话'].map(spotPrompt).map(p=>[p.verb||'',p.detail])))
          """ % json.dumps((WEB / 'actions.js').as_uri()))
        self.assertEqual([['对话', '栖婆婆'], ['查看', '脚印'], ['查看', '足迹'], ['查看', '营地'], ['', '废网'], ['对话', '阿禾的妈妈']], got)

    def test_no_cheerful_chime_when_a_step_ends(self):
        got = self.js("""const rang=[], beep=k=>rang.push(k), spot=(id,done,quiet)=>({id,kind:'story',done,quiet})
          music._resetSfx()
          music.questSfx({spots:[spot('fog_bridge',false,true)]},3,beep); music.questSfx({spots:[spot('fog_bridge',true,true)]},3,beep)
          const quiet=rang.length
          music.questSfx({spots:[spot('x',false)]},3,beep); music.questSfx({spots:[spot('x',true)]},3,beep)
          console.log(JSON.stringify([quiet,rang.length]))""")
        self.assertEqual([0, 1], got)


class ReviewedAgain(Helpers):
    """What the second look at the code found."""
    def walk(self, i, q, seconds=60):
        f = self.f
        f.act(i, 'move', list(center(*q)))
        for _ in range(int(seconds/.075)):
            f.tick(.075)
            if dist(f.players[i]['pos'], center(*q)) < 4:
                break
        return cell(f.players[i]['pos'])

    def free(self, i):
        """The farthest this trainer gets with the stick, any direction, and by a tap on the road."""
        f, best = self.f, 0
        start = list(f.players[i]['pos'])
        for d in ((1, 0), (-1, 0), (0, 1), (0, -1), (.7, .7), (-.7, .7), (.7, -.7), (-.7, -.7)):
            for _ in range(30):
                f.act(i, 'axis', list(d))
                f.tick(.075)
            best = max(best, dist(f.players[i]['pos'], start))
            f.act(i, 'axis', [0, 0])
        f.act(i, 'move', list(center(14, 24)))
        for _ in range(80):
            f.tick(.075)
        return max(best, dist(f.players[i]['pos'], start))

    def test_waiting_at_the_bridge(self):
        """The second trainer hears the old woman, walks to the bridge and waits; the first one finishes: the mist thins."""
        for q in ((7, 22), (8, 22), (9, 22), (7, 23), (8, 23), (9, 24)):
            with self.subTest(cell=q):
                self.setUp()
                f = self.f
                self.enter()
                self.look(1, GRANNY)
                self.shut(1)
                came = self.walk(1, q)
                self.look(0, LEAD)
                self.shut(0)
                self.tick(1)
                self.assertIn(THIN, f.flags)
                f.panel[1] = None
                far = self.free(1)
                self.assertEqual(came, q)
                self.assertGreater(far, 48)

    def test_nobody_covers_her_when_she_comes_to_the_bridge(self):
        """Whoever waited on her very place takes a step aside by themselves, before and while they talk to her."""
        for i, talks in ((0, False), (1, False), (0, True), (1, True)):
            for dt in (.1, .075, 1/30, .025):
                with self.subTest(seat=i, talks=talks, dt=dt):
                    self.setUp()
                    f = self.f
                    self.enter()
                    j = 1-i
                    mine, theirs = (LEAD, GRANNY) if i == 0 else (GRANNY, LEAD)
                    self.look(i, mine)
                    self.shut(i)
                    self.put(i, (7, 22))
                    self.look(j, theirs)
                    f.act(j, 'dismiss', None)
                    f.tick(dt)
                    self.assertIn(THIN, f.flags)
                    if talks:
                        f.act(i, 'dismiss', None)
                        f.act(i, 'site', BRIDGE)
                    for _ in range(round(2/dt)):
                        f.tick(dt)
                    self.assertNotIn(cell(f.players[i]['pos']), BEFORE_HER)
                    self.assertLess(dist(f.players[i]['pos'], center(7, 22)), 74)
                    f.act(i, 'dismiss', None)
                    self.assertGreater(self.free(i), 48)

    def test_story_starts_under_weezing(self):
        """The trainer stands where Weezing will be when the story starts (an older save)."""
        for solo, q in ((False, (30, 17)), (False, (30, 18)), (True, (30, 17)), (True, (30, 18))):
            with self.subTest(solo=solo, cell=q):
                self.g = self.game(solo=solo)
                f = self.f = self.g.field
                for i in (0, 1):
                    f.seen[i].update({ENTER: 1, 'fog_parted': 1})
                self.put(0, q)
                self.put(1, (20, 24))
                self.tick(1)
                self.assertIn(START, f.flags)
                f.panel[:] = [None, None]
                far = self.free(0)
                self.assertGreater(far, 48)

    def test_the_page_changes_while_reading(self):
        """Both read slowly: after 60 s the words of the open talk must stay."""
        f = self.f
        self.enter()
        self.look(0, LEAD)
        self.look(1, GRANNY)
        words = lambda i: [r['text'] for r in f.actions(i)['dialogue']]
        a = words(0), words(1)
        for _ in range(65):
            f.pressed_at[:] = [f.now, f.now]
            self.tick(1)
        self.assertEqual((words(0), words(1)), a)
        self.assertIn(THIN, f.flags)
        self.pick(0, 'more')  # and what they add is still that of the first meeting
        self.assertIn('林子砍开', f.actions(0)['text'])


if __name__ == '__main__':
    unittest.main()
