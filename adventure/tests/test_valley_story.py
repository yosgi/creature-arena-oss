import gzip
import json
import random
import tempfile
import unittest
from collections import deque
from math import dist
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from activities.life import HOUR
from battle.encounter import member
from reading import hold
from rooms import saves
from battle.encounter import Encounter
from rooms.room import Room
from rooms.sending import Sending
from rooms.session import Adventure
from stories import valley, valley_words
from stories import valley_folk as VF
from test_story_order import game, hear
from field.beside import covers
from world.boxes import person
from world.places import SPOTS, STEPS, TRACKS
from world.regions import GATES, MAPS, SITES, Z, cell, center, clear, neighbours, sign_landing

V = SimpleNamespace(**{**vars(valley_words), **vars(valley)})  # the story and its words
VALLEY = V.VALLEY


class Village(unittest.TestCase):
    solo = False

    def setUp(self):
        game = self.game = Adventure()
        if self.solo:
            game.solo = True
        game.open_picker()
        game.choose(0, [0])
        if not self.solo:
            game.choose(1, [1])
        self.f = game.field
        for i in (0, 1):
            self.f.act(i, 'dismiss', None)

    # ---- helpers ----
    def put(self, i, x, y):
        self.f.stop(i)
        self.f.players[i].update(region=VALLEY, pos=center(x, y))

    def open(self, i, key):
        """Walk to a place and open it."""
        f = self.f
        s = f.nearest(i, key) if f.players[i]['region'] == VALLEY else None
        s = s or next(dict(q) for q in f.spots_for(i, VALLEY) if q['id'] == key)
        walls = f.walls(i, VALLEY)
        spots = [(s['x'], s['y']), *neighbours(s['x'], s['y'])]
        self.put(i, *next(q for q in spots if clear(center(*q), VALLEY, walls)))
        f.act(i, 'site', key)
        self.assertIsNotNone(f.panel[i], key)
        return f.actions(i)

    def pick(self, i, cmd):
        point = self.f.actions(i)
        self.assertIn(cmd, dict(point['buttons']))
        self.f.act(i, 'resolve', [point['ticket'], cmd])

    def run_for(self, seconds, dt=.1):
        for _ in range(round(seconds/dt)):
            self.f.tick(dt)

    def text(self, i):
        return self.f.actions(i)['text']

    def seats(self):
        return (0,) if self.solo else (0, 1)

    def close(self):
        for i in self.seats():
            self.f.act(i, 'dismiss', None)

    def enter(self):
        for i in (0, 1):
            self.put(i, 30, 33+(i and not self.solo))
        self.f.tick(.05)
        for i in self.seats():
            self.assertEqual(V.ENTER, self.f.panel[i][0])
        self.close()

    def to_odd(self):
        self.enter()
        self.open(0, V.GRANNY)
        self.close()
        self.open(0, V.ALU)
        self.assertEqual('odd', self.f.valley_phase())
        self.close()

    def to_choice(self):
        self.to_odd()
        self.open(0, V.WELL)
        self.close()
        self.open(0, V.GRAVE)
        self.f.act(0, 'dismiss', None)
        for _ in range(400):
            self.f.tick(.1)
            if self.f.panel[0]:
                break
        self.assertEqual(V.GRAVE_TALK, self.f.panel[0][0])
        self.close()
        self.assertEqual('choice', self.f.valley_phase())
        self.run_for(20)
        self.assertTrue(self.f.valley_visible(V.FOX))

    def look(self, i):
        """Watch the memory of that day and stop at the choice."""
        self.open(i, V.FOX)
        if self.f.panel[i][0] == V.MEMORY:
            self.pick(i, 'truth')
        self.assertEqual(V.FOX, self.f.panel[i][0])

    def vote(self, cmd):
        for i in self.seats():
            self.look(i)
        if self.solo or any(self.f.offline):
            return self.pick(0, cmd)
        hold(self.f, cmd)

    def win(self):
        self.vote('stop')
        self.pick(0, 'fight')
        self.f.finish_trial(self.f.fights[0], 'A')

    def morning(self):
        self.win()
        self.f.close_result(0)
        self.run_for(.3)
        for i in self.seats():
            self.assertEqual(V.FAREWELL, self.f.panel[i][0])
        self.close()
        self.run_for(V.FADE_END+.5)


class Story(Village):
    def test_every_stage_until_the_choice(self):
        f = self.f
        self.enter()
        self.assertEqual(V.GRANNY, f.goal(0)['id'])
        self.put(1, 40, 20)  # out of hearing
        self.open(0, V.GRANNY)
        self.assertIn('拿一枝', self.text(0))
        self.assertTrue(f.keepsake(0, V.FLOWER))
        self.assertIsNone(f.keepsake(1, V.FLOWER))
        view = f.trip_view(1)['valley']
        self.assertEqual([1, 0], view['wear'])
        self.assertEqual(0, view['give'][0])
        self.open(1, V.GRANNY)
        self.assertIn('拿一枝', self.text(1))
        self.close()
        self.assertEqual(V.ALU, f.goal(0)['id'])
        self.open(0, V.ALU)
        self.assertIn(V.ALU_LINE, self.text(0))
        self.assertIn('说过一遍', self.text(0))
        self.pick(0, 'more')
        self.assertIn('先别声张', self.text(0))
        self.assertNotIn('more', dict(f.actions(0)['buttons']))
        self.assertEqual(V.WELL, f.goal(0)['id'])
        self.open(1, V.WELL)
        self.assertTrue(f.trip_view(0)['valley'].get('mirror'))
        self.close()
        self.assertEqual(V.GRAVE, f.goal(1)['id'])

    def test_knocking_twice_also_gives_it_away(self):
        self.enter()
        self.open(0, V.GRANNY)
        self.open(0, V.DOORS[0])
        self.assertEqual('live', self.f.valley_phase())
        first = self.text(0)
        self.close()
        self.open(1, V.DOORS[0])  # they were too far away to hear it the first time
        self.assertEqual('live', self.f.valley_phase())
        self.assertNotIn('说过一遍', self.text(1))
        self.close()
        self.open(0, V.DOORS[0])
        self.assertEqual('odd', self.f.valley_phase())
        self.assertTrue(self.text(0).startswith(first))
        self.assertIn('说过一遍', self.text(0))

    def test_granny_walks_to_the_grave_by_herself(self):
        self.to_odd()
        f, seen = self.f, False
        for _ in range(900):
            f.tick(.1)
            seen = (seen or f.valley_granny.there() and f.valley_granny.goal == V.GRAVE_STAND
                    and f.valley_fox.there())
        self.assertTrue(seen)

    def test_both_must_agree_and_can_change_their_minds(self):
        self.to_choice()
        f = self.f
        self.look(0)
        self.look(1)
        for i in (0, 1):
            self.pick(i, 'stop')  # a plain press decides nothing while both are there
        self.assertNotIn(V.CHOICE, f.flags)
        hold(f, 'stop', 'stay')
        self.assertNotIn(V.CHOICE, f.flags)
        self.assertNotIn('village', f.flags)
        hold(f, 'stop')
        self.assertEqual('stop', f.flags[V.CHOICE])
        self.assertIn('fight', dict(f.actions(0)['buttons']))
        self.pick(0, 'undo')
        self.assertIn(V.CHOICE, f.flags)
        self.assertEqual(('coop', 'undo'), f.joint(0))
        hold(f, 'undo')
        self.assertNotIn(V.CHOICE, f.flags)
        self.assertEqual({'stop', 'stay', 'more'}, set(dict(f.actions(0)['buttons'])))

    def test_losing_can_be_retried(self):
        self.to_choice()
        self.vote('stop')
        self.pick(0, 'fight')
        self.f.finish_trial(self.f.fights[0], 'B')
        self.f.close_result(0)
        self.assertNotIn('village', self.f.flags)
        self.open(0, V.FOX)
        self.assertIn('fight', dict(self.f.actions(0)['buttons']))

    def test_stopping_fades_the_village_and_the_fox_joins_once(self):
        self.to_choice()
        f = self.f
        self.win()
        self.assertEqual(V.STOP, f.flags['village'])
        self.assertTrue(f.open_track('village'))
        f.close_result(0)
        self.run_for(.3)
        self.assertEqual('farewell', f.valley_phase())
        self.close()
        day = f.life.day(f.now)
        self.run_for(1)
        self.assertEqual('fading', f.valley_phase())
        before = f.players[0]['pos'][:]
        f.act(0, 'move', center(20, 33))
        self.run_for(5)
        self.assertEqual(before, f.players[0]['pos'])
        # The houses at the far end have faded, those at the entrance still stand.
        far, near = V.VILLAGE['houses'][0], V.VILLAGE['houses'][-1]
        self.assertNotIn(tuple(far), f.valley_walls())
        self.assertIn(tuple(near), f.valley_walls())
        self.run_for(V.FADE_END)
        self.assertEqual('ruin', f.valley_phase())
        self.assertEqual(day+1, f.life.day(f.now))
        self.assertEqual(6, int(f.life.hour(f.now)))
        for i in (0, 1):
            self.assertEqual(V.DAWN, f.panel[i][0])
        self.run_for(9)
        # it comes over and sits beside you
        self.assertLess(min(dist(f.valley_fox.pos, p['pos']) for p in f.players), 36)
        balls = f.life.bags[1]['balls']
        self.pick(0, 'pet')
        self.assertEqual(0, f.trip_view(1)['valley']['pet'][0])
        self.run_for(3)
        # it does not walk off while being petted
        self.assertLess(dist(f.valley_fox.pos, f.players[0]['pos']), 60)
        self.run_for(1)
        self.assertEqual(V.DAWN, f.panel[0][0])  # it can still be invited after petting
        self.assertIn('没有走开', self.text(0))
        self.pick(1, 'join')
        self.assertFalse(f.shared_story_claimed(V.FOX), 'the friend has not finished')
        self.pick(0, 'later')
        self.assertEqual(balls, f.life.bags[1]['balls'])
        self.run_for(15)
        self.assertFalse(f.valley_visible(V.FOX))
        self.assertEqual([1, 1], [sum(m.get('bond') == 'village' for m in b) for b in f.books])

    def test_in_the_morning_everybody_answers_for_themselves(self):
        """Whoever invites it first does not take the page of the other away. It joins once, whatever the order."""
        def foxes():
            return [sum(m.get('bond') == 'village' for m in b) for b in self.f.books]
        for first in (0, 1):
            for theirs in (('pet', 'later'), ('pet', 'join'), ('join',), ('later',)):
                for after in (False, True):  # the friend answers before the invitation, or after it
                    with self.subTest(first=first, theirs=theirs, after=after):
                        self.setUp()
                        self.to_choice()
                        self.morning()
                        f, friend, rows = self.f, 1-first, list(theirs)
                        if not after:
                            self.pick(friend, rows.pop(0))
                        self.pick(first, 'join')
                        while rows:
                            self.assertEqual(V.DAWN, f.panel[friend] and f.panel[friend][0] or self.run_for(5) or f.panel[friend][0])
                            self.assertEqual([0, 0], foxes())
                            self.pick(friend, rows.pop(0))
                        self.run_for(6)
                        self.assertEqual([1, 1], foxes())
                        self.run_for(30)
                        self.assertEqual([1, 1], foxes())
                        self.assertNotIn(V.INVITED, f.flags)

    def test_the_page_after_stroking_it_belongs_to_whoever_stroked_it(self):
        """The one who has answered already does not read along, or an answer would count for both again."""
        for first in ('join', 'later'):
            with self.subTest(first):
                self.setUp()
                self.to_choice()
                self.morning()
                f = self.f
                self.pick(0, first)
                self.pick(1, 'pet')
                for _ in range(60):
                    self.run_for(.1)
                    self.assertIsNone(f.panel[0])
                self.assertEqual(V.DAWN, f.panel[1][0])

    def test_an_invitation_at_the_grave_is_done_at_once(self):
        """There one asks for both, and the friend only reads along."""
        self.to_choice()
        self.morning()
        for i in (0, 1):
            self.pick(i, 'later')
        self.run_for(20)
        f = self.f
        self.open(0, V.FOX)
        self.run_for(.5)
        self.pick(0, 'join')
        self.run_for(1)
        self.assertTrue(f.shared_story_claimed(V.FOX))

    def test_it_waits_for_nobody_who_is_gone(self):
        for how in ('offline', 'asleep', 'slow', 'away', 'loaded'):
            with self.subTest(how):
                self.setUp()
                self.to_choice()
                self.morning()
                f = self.f
                f.pressed_at = [f.now, f.now]
                self.pick(0, 'join')
                self.assertFalse(f.shared_story_claimed(V.FOX))
                if how == 'offline':
                    f.offline[1] = True
                elif how == 'away':
                    f.players[1].update(region=Z('tide_town'), pos=center(30, 25))
                elif how == 'loaded':
                    f.panel[1] = None
                for _ in range(70 if how in ('asleep', 'slow') else 1):
                    if how != 'asleep':
                        f.pressed_at = [f.now, f.now]
                    self.run_for(1)
                self.assertTrue(f.shared_story_claimed(V.FOX))
                self.assertEqual([1, 1], [sum(m.get('bond') == 'village' for m in b) for b in f.books])

    def test_the_fox_waits_at_the_grave(self):
        self.to_choice()
        self.morning()
        self.pick(0, 'later')
        self.close()
        self.run_for(20)
        self.open(0, V.FOX)
        self.pick(0, 'join')
        self.assertTrue(self.f.shared_story_claimed('village'))
        self.assertEqual('ninetales', self.f.books[0][-1]['form'])

    def test_staying_changes_the_valley_the_next_day(self):
        self.to_choice()
        f = self.f
        self.vote('stay')
        self.assertEqual(V.LEAVE, f.flags['village'])
        self.assertTrue(f.open_track('village'))
        self.assertEqual(V.STAY, f.panel[1][0])
        self.close()
        self.put(0, 9, 32)
        self.run_for(30)
        self.assertEqual(V.SEND, f.panel[0][0])
        self.close()
        # Days pass while someone is in the valley: nothing changes before their eyes.
        f.life.offset += 24*HOUR
        self.run_for(1)
        self.assertEqual('kept', f.valley_phase())
        for p in f.players:
            p.update(region=Z('tide_town'), pos=center(30, 25))
        self.run_for(1)
        self.assertEqual('rest', f.valley_phase())
        self.open(0, V.FOX)
        self.assertIn('干了的花', self.text(0))
        self.assertEqual({'pet', 'lay'}, set(dict(f.actions(0)['buttons'])))
        self.pick(0, 'lay')
        self.assertIn(V.LAID, f.flags)
        self.open(0, V.FOX)
        self.assertNotIn('lay', dict(f.actions(0)['buttons']))
        self.assertFalse(f.shared_story_claimed('village'))

    def test_guest_and_the_note(self):
        f = self.f
        self.enter()
        for part in ('灯塔', '有人劝', '灯塔'):
            self.open(0, V.GUEST)
            self.assertIn(part, self.text(0))
        self.assertFalse(f.valley_visible(V.NOTE))
        for end, phase in ((V.STOP, 'ruin'), (V.LEAVE, 'rest')):
            f.flags.update({'village': end, V.REST: '1'})
            self.assertEqual(phase, f.valley_phase())
            self.assertFalse(f.valley_visible(V.GUEST))
            self.assertIn('往北走', self.open(0, V.NOTE)['text'])

    def test_narration_is_never_taken_for_a_speaker(self):
        self.to_choice()
        f, names = self.f, {p['name'] for p in self.f.players}
        people = names | {'主角 A', '主角 B', '旁白', '阿禄', '绯婆婆', '孩子', '阿谷', '旅人', '屋里的人', '石榴婶', '小灶'}
        for phase in ('live', 'odd', 'choice', 'kept', 'ruin', 'rest'):
            f.valley_phase = lambda phase = phase: phase
            for key in V.STORY-{V.FAREWELL}:
                f.panel[0] = (key, 999)
                point = f.valley_point(0, key, 999)
                self.assertLessEqual(len(point['dialogue']), 3, (phase, key))
                for row in point['dialogue']:
                    self.assertIn(row['speaker'], people, (phase, key))


class Together(Village):
    def test_one_can_decide_while_the_other_is_offline(self):
        for cmd in ('stop', 'stay'):
            self.setUp()
            self.to_choice()
            self.look(0)
            self.f.offline[1] = True
            self.f.stop(1)
            self.pick(0, cmd)
            self.assertNotEqual('choice' if cmd == 'stay' else None, self.f.valley_phase())
            self.assertTrue(self.f.valley_can_fight() if cmd == 'stop'
                            else self.f.flags[V.FOX] == V.LEAVE)

    def test_an_online_friend_still_has_a_say(self):
        self.to_choice()
        self.look(0)
        self.pick(0, 'stop')
        self.assertFalse(self.f.valley_can_fight())

    def test_what_both_chose_together_begins_without_another_question(self):
        for far in (False, True):
            with self.subTest(far=far):
                self.setUp()
                f = self.f
                self.to_choice()
                self.vote('stop')
                self.assertEqual(('coop', 'undo'), f.joint(0))
                if far:  # they answer from where they stand
                    f.players[1]['pos'] = center(26, 33)
                hold(f, 'coop')
                self.assertIsNone(f.invite)
                self.assertTrue(f.fights[0])
                self.assertIs(f.fights[0], f.fights[1])

    def test_whoever_goes_to_the_fox_hides_neither_it_nor_the_old_woman(self):
        f = self.f
        self.to_choice()
        self.vote('stop')
        self.close()
        for i in (0, 1):
            f.seen[i][V.MEMORY] = 1
        self.put(1, 40, 20)
        for _ in range(3):  # the memory of that day comes back to whoever closed it at once
            self.put(0, 30, 37)
            self.run_for(1)
            self.close()
        for start in ((27, 35), (33, 36), (30, 38)):
            f.panel[0] = None
            self.put(0, *start)
            f.act(0, 'site', V.FOX)
            for _ in range(80):
                self.run_for(.1)
                if f.panel[0]:
                    break
            self.assertEqual(V.FOX, f.panel[0][0])
            self.assertEqual((31, 35), cell(f.players[0]['pos']), start)

    def test_a_friend_who_sleeps_is_not_pulled_into_the_battle(self):
        f = self.f
        self.to_choice()
        self.vote('stop')
        f.pressed_at[1] = f.now-99
        for _ in range(15):
            if f.panel[0] and f.joint(0):
                f.act(0, 'pledge', [f.panel[0][1], 'coop'])
            f.tick(.1)
            f.pressed_at[1] = f.now-99
        self.assertIsNone(f.fights[1])

    def test_changing_your_mind_cancels_the_invite(self):
        f = self.f
        self.to_choice()
        self.vote('stop')
        # The friend is on the way elsewhere, so this is an invitation and not a start at once.
        f.players[1].update(region=0)
        self.pick(0, 'coop')
        ticket = f.invite['ticket']
        self.open(0, V.FOX)
        self.pick(0, 'undo')
        self.assertIsNone(f.invite)
        f.act(1, 'reply', [ticket, True])
        self.assertEqual([None, None], f.fights)

    def test_a_fight_is_not_frozen_while_the_village_fades(self):
        f = self.f
        self.to_choice()
        self.win()
        f.close_result(0)
        self.run_for(.3)
        self.close()
        self.run_for(1)
        self.assertEqual('fading', f.valley_phase())
        self.assertTrue(f.valley_watching(0) and f.valley_watching(1))
        f.fights[0] = object()
        self.assertFalse(f.valley_watching(0))
        self.assertTrue(f.valley_watching(1))
        f.fights[0] = None


    def goodbye(self):
        """Won together, and trainer 1 has put the controller down."""
        f = self.f
        self.to_choice()
        self.win()
        f.players[1].update(region=VALLEY, pos=center(31, 35))
        f.pressed_at[1] = f.now-1000
        f.close_result(0)
        self.run_for(.5)

    def test_whoever_sleeps_through_the_farewell_is_told_afterwards(self):
        f = self.f
        self.goodbye()
        self.assertEqual(V.FAREWELL, f.panel[0][0])
        f.act(0, 'dismiss', None)
        self.run_for(1)
        self.assertEqual('fading', f.valley_phase())
        self.run_for(V.FADE_END+1)
        self.assertEqual('ruin', f.valley_phase())
        self.assertEqual(V.DAWN, f.panel[0][0])
        self.assertFalse(f.panel[1] and f.panel[1][0] == V.DAWN)  # first the evening, then the question
        f.act(1, 'move', center(31, 36))
        for _ in range(100):
            for i in (0, 1):
                if f.panel[i] and f.panel[i][0] == V.DAWN:
                    f.act(i, 'dismiss', None)
            self.run_for(.2)
            if f.panel[1] and f.panel[1][0] == V.FAREWELL:
                break
        self.assertEqual(V.FAREWELL, f.panel[1][0])
        self.assertIn('错过了那个傍晚', self.text(1))
        self.assertIn(f.players[0]['name'], self.text(1))
        self.finish(1)
        self.run_for(1)
        self.assertEqual(V.DAWN, f.panel[1][0])
        self.assertIn('join', dict(f.actions(1)['buttons']))
        f.act(1, 'dismiss', None)
        self.run_for(20)
        self.assertFalse(f.panel[1] and f.panel[1][0] in (V.FAREWELL, V.DAWN))
        self.assertTrue(f.valley_visible(V.FOX))

    def test_whoever_was_on_another_map_is_told_as_well(self):
        f = self.f
        self.to_choice()
        self.win()
        f.players[1].update(region=Z('tide_town'), pos=center(30, 25))
        f.close_result(0)
        self.run_for(.5)
        f.act(0, 'dismiss', None)
        self.run_for(V.FADE_END+2)
        self.assertEqual('ruin', f.valley_phase())
        self.assertIn([V.FAREWELL, VALLEY], [row[:2] for row in f.unread[1]])
        self.assertIsNone(f.panel[1])
        self.put(1, 31, 35)
        f.act(0, 'dismiss', None)
        self.run_for(20)
        self.assertEqual(V.FAREWELL, f.panel[1][0])

    def finish(self, i):
        """Read this talk to its last line and close it."""
        rows = self.f.actions(i)['dialogue']
        self.f.heard_out(i, self.f.panel[i][1])
        self.f.act(i, 'dismiss', [self.f.panel[i][1], len(rows)-1])

    def away(self, i):
        self.f.players[i].update(region=Z('tide_town'), pos=center(30, 25))

    def test_each_is_told_in_full_what_only_the_friend_has_heard(self):
        f = self.f
        self.enter()
        self.open(0, V.GRANNY)
        self.close()
        self.away(1)
        for _ in range(2):
            self.open(0, V.DOORS[1])
            text = self.text(0)
            self.finish(0)
        self.assertIn('说过一遍', text)
        self.assertEqual('odd', f.valley_phase())
        self.open(0, V.DOORS[1])
        self.assertNotIn('说过一遍', self.text(0))
        self.finish(0)
        self.away(0)
        for part in (False, True):
            self.open(1, V.DOORS[1])
            self.assertEqual(part, '说过一遍' in self.text(1))
            self.finish(1)
        for i, part in ((0, '灯塔'), (0, '有人劝'), (1, '灯塔'), (1, '有人劝')):
            self.away(1-i)
            self.open(i, V.GUEST)
            self.assertIn(part, self.text(i))
            self.finish(i)

    def test_each_sees_the_fox_asleep_by_the_grave_for_the_first_time(self):
        f = self.f
        f.flags.update({V.MET: '1', 'village': V.LEAVE, V.REST: '1'})
        for i in (0, 1):
            self.away(1-i)
            for part in (True, False):
                self.open(i, V.FOX)
                self.assertEqual(part, '干了的花' in self.text(i))
                self.finish(i)

    def test_after_a_defeat_the_words_agree_with_the_journal(self):
        f = self.f
        for level, part in ((5, '东边的草地'), (11, '歇一口气')):
            with self.subTest(level=level):
                for i in (0, 1):
                    f.books[i][:] = [member(k, level, 'tide_town') for k in ('charmander', 'sentret', 'hoppip')]
                    f.party[i], f.players[i]['slot'] = [0, 1, 2], 0
                with mock.patch.object(f, 'notice') as notice, mock.patch.object(f, 'valley_phase', return_value='choice'):
                    f.valley_after_trial(SimpleNamespace(site=dict(id=V.FOX), seats=(0, 1)), 'B')
                self.assertEqual([part in str(c.args[1]) for c in notice.call_args_list], [True, True])

    def test_the_friend_beside_one_has_heard_it_too(self):
        f = self.f
        self.enter()
        self.open(0, V.GRANNY)
        self.close()
        self.put(0, 14, 32)
        self.put(1, 14, 33)
        self.open(0, V.DOORS[1])
        self.assertEqual('live', f.valley_phase())
        self.assertEqual([1, 1], [h.get(V.DOORS[1]) for h in f.valley_heard])

    def test_the_dish_on_the_long_table_never_empties(self):
        f = self.f
        self.enter()
        self.open(0, V.GRANNY)
        self.close()
        self.put(0, 20, 33)
        f.act(0, 'interact', {'play': V.TABLE})
        self.run_for(1)
        self.assertIsNotNone(f.rest[0])
        self.assertIsNone(f.panel[0])
        self.run_for(V.BITE+.5)
        self.assertEqual(V.MEAL, f.panel[0][0])
        self.assertEqual('odd', f.valley_phase())
        self.run_for(1)
        self.assertEqual(V.TABLE, f.rest[0]['id'])  # nobody gets up over these words
        self.assertNotIn('影子', self.text(0))


class Shadows(Village):
    """The missing shadows are spoken of where one sees them: in the open, beside the children."""
    def look(self):
        for i in (0, 1):
            self.put(i, 18+i, 33)
        self.run_for(.3)

    def test_the_ground_is_looked_at_beside_the_children_once(self):
        f = self.f
        self.to_odd()
        self.run_for(1)
        self.assertFalse([p for p in f.panel if p and p[0] == V.LOOK])  # not among the houses
        self.look()
        self.assertEqual(V.LOOK, f.panel[0][0])
        self.assertIn('影子', self.text(0))
        self.run_for(4)
        self.assertEqual(set(V.LOOKING[:len(self.seats())]) | set(V.LOOKING), {cell(p['pos']) for p in f.players})
        self.assertEqual(1, f.trip_view(0)['valley']['look'])
        self.close()
        self.run_for(3)
        self.assertNotIn('look', f.trip_view(0)['valley'])
        self.assertEqual([None, None], f.panel)

    def test_nobody_talks_from_behind_a_roof(self):
        f = self.f
        self.to_odd()
        for i in (0, 1):
            f.seen[i][V.LOOK] = 1
        self.open(0, V.ALU)
        self.put(0, 22, 33)
        self.put(1, 25, 35)
        self.assertTrue(f.valley_behind_roof(f.players[1]['pos']))
        f.act(0, 'site', V.ALU)
        self.run_for(4)
        self.assertIsNotNone(f.panel[0])
        for p in f.players:
            self.assertFalse(f.valley_behind_roof(p['pos']), cell(p['pos']))


class ShadowsAlone(Shadows):
    solo = True


class TheWayToTheGrave(Village):
    def test_she_leads_there_and_waits(self):
        f = self.f
        self.to_odd()
        self.run_for(1)
        with mock.patch.object(f, 'notice', wraps=f.notice) as notice:
            self.open(0, V.WELL)
            f.valley_granny, f.valley_stop, f.valley_wait = V.Walker(V.FIELD), 0, f.now+9
            self.run_for(2)
            self.assertEqual(0, notice.call_count)  # not while they still read
            self.close()
            self.run_for(1)
        self.assertEqual(V.GRAVE_STAND, f.valley_granny.goal)
        self.assertEqual(2, sum('石阶' in str(c.args[1]) for c in notice.call_args_list))
        goal = f.valley_goal_location(V.FOX)
        self.assertEqual(cell(f.valley_granny.pos), (goal['x'], goal['y']))
        self.assertIn('跟着', goal['name'])
        self.run_for(40)
        self.assertTrue(f.valley_granny.at(V.GRAVE_STAND))  # she stays until somebody comes
        self.assertEqual('odd', f.valley_phase())
        goal = f.valley_goal_location(V.FOX)
        self.assertEqual(V.VILLAGE['grave'], (goal['x'], goal['y']))
        self.put(0, 17, 27)
        self.run_for(1)
        self.assertEqual(V.GRAVE_TALK, f.panel[0][0])

    def test_the_name_on_the_stone_comes_once(self):
        f = self.f
        self.to_odd()
        self.open(0, V.GRAVE)
        self.assertNotIn('谁的墓', self.text(0))
        self.assertNotIn('「绯」', self.text(0))
        f.act(0, 'dismiss', None)
        for _ in range(400):
            f.tick(.075)
            if f.panel[0]:
                break
        self.assertEqual(V.GRAVE_TALK, f.panel[0][0])
        self.assertIn('谁的墓', self.text(0))
        self.assertTrue(f.valley_fox.at(V.FOX_GRAVE))  # the words speak of it
        self.assertIn('「绯」', self.text(0))


class NobodyIsWalkedThrough(Village):
    def test_granny_and_the_fox_go_round_whoever_stands_in_the_street(self):
        f = self.f
        self.to_odd()
        f.flags.pop(V.ODD)
        for i in (0, 1):
            f.seen[i][V.LOOK] = 1
        for at in ((25, 32), (19, 32), (13, 32), (16, 32), (22, 33)):
            with self.subTest(at=at):
                f.valley_granny, f.valley_fox = V.Walker((28, 32)), V.Walker((29, 32))
                f.valley_stop, f.valley_wait = 0, 0
                self.put(0, *at)
                self.put(1, at[0], at[1]+1)
                near = 99
                for _ in range(round(45/.075)):
                    f.tick(.075)
                    near = min(near, *(dist(p['pos'], who.pos) for p in f.players for who in (f.valley_granny, f.valley_fox)))
                self.assertGreater(near, 14)

    def test_the_choice_is_reached_whoever_stands_there(self):
        f = self.f
        f.flags.update({k: '1' for k in (V.MET, V.ODD, V.SEEN_WELL, V.SEEN_GRAVE)})
        for i in (0, 1):
            f.seen[i].update({V.ENTER: 1, V.LOOK: 1})
        f.valley_granny, f.valley_fox = V.Walker(V.GRAVE_STAND), V.Walker(V.FOX_GRAVE)
        self.put(0, *V.MOUTH)
        self.put(1, *V.FOX_MOUTH)
        self.run_for(40, .075)
        self.assertTrue(f.valley_visible(V.FOX))


class NobodyHidesThem(Village):
    """At the key moments the trainers stand beside Granny Fei and Ninetales, not before them (field/beside.py)."""
    def clear(self, *more):
        f = self.f
        for p in f.players:
            for box in (*V.boxes(f, 'granny', 'fox'), *more):
                self.assertFalse(covers(p['pos'], box), cell(p['pos']))
            self.assertFalse(f.valley_behind_roof(p['pos']), cell(p['pos']))

    def at_the_mouth(self, **flags):
        f = self.f
        f.flags.update({**PagesStayReadable.STAGES['choice'], **flags})
        for i in (0, 1):
            f.seen[i].update({V.ENTER: 1, V.LOOK: 1})
        f.valley_granny, f.valley_fox = V.Walker(V.MOUTH), V.Walker(V.FOX_MOUTH)
        self.put(0, 30, 35)
        self.put(1, 29, 35)
        for p in f.players:
            p['pos'] = [p['pos'][0], p['pos'][1]+9]  # at the lower edge of the cell

    def test_at_the_choice(self):
        self.at_the_mouth()
        for i in (0, 1):
            self.f.seen[i][V.MEMORY] = 1
        self.f.act(0, 'site', V.FOX)
        self.run_for(5)
        self.assertEqual(V.FOX, self.f.panel[0][0])
        self.clear()

    def test_at_the_farewell(self):
        self.at_the_mouth(**{V.FOX: V.STOP, V.FADE: 'wait'})
        self.run_for(5)
        self.assertEqual(V.FAREWELL, self.f.panel[0][0])
        self.clear()
        self.close()
        self.run_for(20)
        self.assertEqual('fading', self.f.valley_phase())
        self.clear()

    def test_at_the_grave(self):
        f = self.f
        f.flags.update(PagesStayReadable.STAGES['well'])
        for i in (0, 1):
            f.seen[i].update({V.ENTER: 1, V.LOOK: 1})
        f.valley_granny, f.valley_fox, f.valley_stop = V.Walker(V.GRAVE_STAND), V.Walker(V.FOX_GRAVE), 1
        self.put(0, 15, 26)
        self.put(1, 18, 26)
        self.run_for(5)
        self.assertEqual(V.GRAVE_TALK, f.panel[0][0])
        self.clear(person(*V.VILLAGE['grave']))


class NobodyHidesThemAlone(NobodyHidesThem):
    solo = True


class FaceToFace(Village):
    def test_whoever_comes_from_below_does_not_stand_before_the_face(self):
        f = self.f
        f.flags.update({V.MET: '1'})
        for i in (0, 1):
            f.seen[i].update({V.ENTER: 1, V.LOOK: 1, V.FLOWER: 1})
        f.init_valley()
        self.run_for(1)
        for key in (V.GRANNY, V.ALU, V.GU, V.AUNTIE, V.TINDER):
            with self.subTest(key):
                self.close()
                who = f.valley_granny if key == V.GRANNY else f.valley_locals.get(key)
                pos = who.pos if who else center(SPOTS[key]['x'], SPOTS[key]['y'])
                x, y = cell(pos)
                near = [(x, y+1), (x, y-1), (x-1, y), (x+1, y)]
                self.put(0, *next(q for q in near if clear(center(*q), VALLEY, f.walls(0, VALLEY))))
                self.put(1, x+4, y+3)
                f.open_talk(0, key)
                self.assertEqual(key, f.panel[0][0])
                self.run_for(3)
                self.assertEqual(key, f.panel[0][0])  # the page stays
                u, v = who.pos if who else pos
                self.assertFalse(covers(f.players[0]['pos'], (u-14, v-34, u+14, v+8)), f.players[0]['pos'])


class PagesStayReadable(Village):
    """A page stays open while the friend moves the story on: what is really sent never fails."""
    STAGES = {'live': {V.MET: '1'}, 'odd': {V.MET: '1', V.ODD: '1'}}
    STAGES['well'] = {**STAGES['odd'], V.SEEN_WELL: '1'}
    STAGES['choice'] = {**STAGES['well'], V.SEEN_GRAVE: '1'}
    STAGES['guard'] = {**STAGES['choice'], V.CHOICE: 'stop'}
    STAGES['farewell'] = {**STAGES['choice'], V.FOX: V.STOP, V.FADE: 'wait', V.DAY: '0'}
    STAGES['ruin'] = {**STAGES['farewell'], V.FADE: 'done'}
    STAGES['kept'] = {**STAGES['choice'], V.FOX: V.LEAVE, V.DAY: '0'}
    STAGES['rest'] = {**STAGES['kept'], V.REST: '1'}

    def send(self, language):
        room, out = Room(), Sending.__new__(Sending)
        room.game = self.game
        out.room, out.i, out.frame, out.client = room, 0, None, SimpleNamespace(language=language, closed=False)
        self.assertTrue(out.message())

    def stage(self, name):
        flags = self.f.flags
        for key in {k for stage in self.STAGES.values() for k in stage}:
            flags.pop(key, None)
        flags.update(self.STAGES[name])
        self.f.valley_fading = None

    def test_every_page_over_every_change(self):
        f = self.f
        opened = 0
        for i in (0, 1):
            f.seen[i].update({V.ENTER: 1, V.LOOK: 1, V.FLOWER: 1})
        for before in self.STAGES:
            self.stage(before)
            f.init_valley()
            keys = sorted(k for k in V.STORY if k in V.TALKS or f.valley_visible(k))
            for key in keys:
                for after in list(self.STAGES)[list(self.STAGES).index(before)+1:]:  # the story never goes back
                    with self.subTest(page=key, before=before, after=after):
                        self.stage(before)
                        f.panel = [None, None]
                        for i in (0, 1):
                            self.put(i, 28+i, 33)
                        f.open_talk(0, key)
                        opened += 1
                        self.stage(after)
                        self.send('zh')
                        for cmd, *_ in list((f.actions(0) or {}).get('buttons') or ())[:3]:
                            if f.panel[0]:
                                f.act(0, 'resolve', [f.panel[0][1], cmd])
                        f.tick(.075)
                        self.send('en')
                        f.fights, f.results = [None, None], [None, None]
        self.assertGreater(opened, 400)


class Locals(Village):
    def at_hour(self, hour):
        f = self.f
        life = f.life
        life.offset += ((hour-life.hour(f.now)) % 24)*HOUR
        f.sky = 'clear'

    def test_they_go_where_the_hour_wants_them(self):
        f = self.f
        for i in (0, 1):
            self.put(i, 45, 30)
        for hour in (12, 18, 7):
            self.at_hour(hour)
            self.run_for(45)
            for key, who in f.valley_locals.items():
                self.assertLess(dist(center(*VF.PLACES[key][who.part]), who.pos), 1, (hour, key))
                self.assertTrue(clear(who.pos, VALLEY, f.valley_walls()))
                self.assertTrue(f.valley_visible(key))
        self.at_hour(22)
        self.run_for(45)
        self.assertFalse(f.valley_visible(V.AUNTIE))
        self.assertEqual([], f.trip_view(0)['valley']['folk'])

    def test_a_step_of_any_length_ends(self):
        """What was left of a step once shrank for ever without reaching 0, and the whole room stood still."""
        f = self.f
        f.valley_settled, f.valley_local_part = True, lambda key: 'sort'
        for i in (0, 1):
            self.put(i, 5, 41)
        who = f.valley_locals[V.AUNTIE]
        chance = random.Random(1)
        for _ in range(3000):
            who.part, who.goal = 'sort', VF.PLACES[V.AUNTIE]['sort']
            who.pos = [center(38, 36)[0]+chance.uniform(1, 24), center(38, 36)[1]]
            who.waypoints = [list(center(38, 36))]
            f.tick_valley_folk(chance.uniform(.002, .1))

    def test_every_word_comes_once_in_its_turn(self):
        f = self.f
        for i in (0, 1):
            self.put(i, 40, 34)
        self.at_hour(12)
        self.run_for(1)
        said = []
        for _ in range(3):
            self.open(0, V.AUNTIE)
            said.append(self.text(0))
            self.close()
        self.assertEqual(3, len(set(said)))


class Flowers(Village):
    def test_whoever_goes_straight_to_her_sees_the_village_first(self):
        f = self.f
        self.put(0, 33, 33)
        self.put(1, 34, 33)
        f.act(0, 'site', V.GRANNY)
        for _ in range(60):
            f.tick(.05)
            if f.panel[0]:
                break
        self.assertEqual(V.ENTER, f.panel[0][0])

    def test_both_get_one_when_they_stand_together_and_later_ones_their_own(self):
        f = self.f
        self.enter()
        self.put(1, 31, 35)
        self.open(0, V.GRANNY)
        self.assertEqual([1, 1], [f.seen[i].get(V.FLOWER) for i in (0, 1)])
        self.assertTrue(all(f.keepsake(i, V.FLOWER) for i in (0, 1)))
        f.tick(.05)
        self.assertEqual(f.actions(0)['text'], f.actions(1)['text'])
        self.assertEqual([1, 1], f.trip_view(0)['valley']['wear'])

    def test_one_who_is_far_away_gets_theirs_later(self):
        f = self.f
        self.enter()
        self.put(1, 40, 20)
        self.open(0, V.GRANNY)
        self.close()
        self.assertNotIn(V.FLOWER, f.seen[1])
        self.open(1, V.GRANNY)
        self.assertIn(V.FLOWER, f.seen[1])


class WildBattle(Village):
    """The grass to which the journal sends them: a wild battle there is no battle of the story."""

    def reach(self, stage):
        self.setUp()
        self.to_choice()
        if stage != 'choice':
            self.vote('stop')
        if stage == 'farewell':
            self.pick(0, 'fight')
            self.f.finish_trial(self.f.fights[0], 'A')
            for i in self.seats():
                self.f.close_result(i)
        self.close()

    def test_the_page_goes_on_during_a_wild_battle_and_after_it(self):
        for stage in ('choice', 'guard', 'farewell'):
            self.reach(stage)
            f = self.f
            with self.subTest(stage, phase=f.valley_phase()):
                f.panel, f.words = [None, None], [[], []]
                x, y = f.players[0]['pos']
                m = f.spawn(VALLEY, [x+20, y], 'pidgey')
                f.now += 5
                f.act(0, 'challenge', m['id'])
                self.assertIsInstance(f.fights[0], Encounter)
                for i in self.seats():
                    self.game.view(i)
                self.assertFalse(self.game.view(0)['quiet'])
                f.finish(0, 'victory')
                self.assertTrue(f.results[0])
                for i in self.seats():
                    self.game.view(i)
                self.assertFalse(self.game.view(0)['quiet'])


class WildBattleAlone(WildBattle):
    solo = True


class AtTheGrave(Village):
    def test_she_finishes_her_words_there_when_it_was_the_last_clue(self):
        f = self.f
        self.enter()
        f.flags.update({V.ODD: '1', V.SEEN_WELL: '1'})
        f.valley_granny, f.valley_fox = V.Walker(V.GRAVE_STAND), V.Walker(V.FOX_GRAVE)
        for i in (0, 1):
            self.put(i, 18+i, 27-i)
        self.open(0, V.GRAVE)
        self.assertEqual(V.GRAVE_TALK, f.panel[0][0])
        self.assertEqual('choice', f.valley_phase())
        was = list(f.valley_granny.pos), list(f.valley_fox.pos)
        self.run_for(3)
        self.assertEqual(was, (f.valley_granny.pos, f.valley_fox.pos))
        self.close()
        self.run_for(3)
        self.assertNotEqual(was[0], f.valley_granny.pos)


class Guest(Village):
    def test_a_ghost_is_asked_to_the_table_and_the_bowl_stays(self):
        f = self.f
        self.enter()
        self.open(0, V.GRANNY)
        self.close()
        f.add_mon(0, member('gastly', 9, VALLEY))
        f.players[0].update(slot=len(f.books[0])-1, lead='gastly')
        f.gains = [None, None]
        self.put(0, 19, 33)
        self.run_for(6)  # until the name of the map has gone
        f.act(0, 'site', 'egg.red_table')
        self.run_for(1)
        self.assertIsNotNone(f.egg_scene)
        for _ in range(400):
            f.tick(.1)
            if not f.egg_scene:
                break
        self.assertIsNone(f.egg_scene)
        self.assertIn(V.BOWL, f.flags)
        self.assertEqual(1, f.trip_view(0)['valley']['cup'])


class Alone(Village):
    solo = True

    def test_the_companion_sits_down_as_well_and_both_stay_seated_over_the_meal(self):
        f = self.f
        f.flags[V.MET], f.seen[0][V.ENTER] = '1', 1
        self.put(0, 20, 33)
        self.put(1, 17, 33)
        f.act(0, 'interact', {'play': V.TABLE})
        for _ in range(100):
            self.run_for(.1)
            if f.panel[0]:
                break
        self.assertEqual(V.MEAL, f.panel[0][0])
        self.run_for(2)
        self.assertEqual([V.TABLE]*2, [r and r['id'] for r in f.rest])
        f.act(0, 'dismiss', None)
        f.act(0, 'move', center(16, 33))
        self.run_for(1)
        self.assertEqual([None, None], f.rest)

    def test_one_player_decides_alone(self):
        self.to_choice()
        self.morning()
        self.assertEqual(V.DAWN, self.f.panel[0][0])
        self.pick(0, 'join')
        self.assertTrue(self.f.shared_story_claimed('village'))


class QuietMorning(Village):
    solo = True

    def test_it_is_stroked_beside_them_and_the_news_wait(self):
        """The page closed, Ninetales was gone, and two seconds later the friend was glad about an evolution."""
        for x, y in ((31, 35), (40, 34)):
            with self.subTest((x, y)):
                self.setUp()
                f = self.f
                self.to_choice()
                self.win()
                f.mate_grew('cyndaquil', 'quilava')
                f.close_result(0)
                self.run_for(.3)
                self.close()
                self.run_for(V.FADE_END+.5)
                f.players[0]['pos'] = center(x, y)  # the page stays open
                f.valley_fox.pos, f.valley_fox.goal, f.valley_fox.path = list(center(*V.FOX_GRAVE)), V.FOX_GRAVE, []
                f.news_from = f.news_next = f.calm = 0
                self.assertEqual(V.DAWN, f.panel[0][0])
                chosen = f.now
                self.pick(0, 'pet')
                beside = 0
                while not f.panel[0]:
                    f.tick(.1)
                    self.assertLess(f.now, chosen+20)
                    self.assertFalse(f.banter or any(f.speech))
                    pet = f.trip_view(0)['valley'].get('pet')
                    if pet and pet[1] < 4:
                        self.assertLess(dist(f.valley_fox.pos, f.players[0]['pos']), 66)
                        beside += .1
                self.assertGreater(beside, 3)
                self.assertEqual(V.DAWN, f.panel[0][0])  # it is still there, and they are asked again
                self.pick(0, 'later')
                self.close()
                self.run_for(6)
                self.assertFalse(f.banter or any(f.speech))
                f.players[1]['pos'] = [x*24+36, y*24+12]
                for _ in range(600):
                    f.tick(.1)
                    f.act(0, 'dismiss', None)  # a word about the road
                    if not f.mate_news:
                        break
                else:
                    self.fail('she never tells it')

    def test_a_page_left_open_for_long_does_not_cost_the_question(self):
        """After 25 seconds with a page open nobody was asked any more."""
        for solo in (True, False):
            for open_for in (10, 40):
                with self.subTest(solo=solo, open_for=open_for):
                    type(self).solo = solo
                    self.addCleanup(setattr, type(self), 'solo', True)
                    self.setUp()
                    f = self.f
                    self.to_choice()
                    self.morning()
                    f.players[0]['pos'] = center(34, 36)
                    f.open_talk(0, V.DAWN)
                    self.run_for(3)
                    self.pick(0, 'pet')
                    self.run_for(1)
                    f.open_talk(0, V.ALU)
                    for _ in range(open_for*10):
                        f.pressed_at[:] = [f.now, f.now]
                        f.tick(.1)
                    self.assertEqual(V.ALU, f.panel[0][0])
                    f.act(0, 'dismiss', None)
                    for _ in range(50):
                        f.pressed_at[:] = [f.now, f.now]
                        f.tick(.1)
                    self.assertEqual(V.DAWN, f.panel[0] and f.panel[0][0])

    def test_it_does_not_leave_the_moment_the_page_is_closed(self):
        """Seen in play: the page went without an answer of Ninetales, and it had left the picture before one looked."""
        for how in ('later', 'dismiss'):
            with self.subTest(how):
                self.setUp()
                f = self.f
                self.to_choice()
                self.win()
                f.mate_grew('cyndaquil', 'quilava')
                f.close_result(0)
                self.run_for(.3)
                self.close()
                self.run_for(V.FADE_END+.5)
                self.put(0, 34, 36)
                self.put(1, 31, 34)
                f.tide_open(0, V.DAWN)
                self.run_for(4)
                f.news_from = f.news_next = f.calm = 0
                self.assertEqual(V.DAWN, f.panel[0][0])
                if how == 'later':
                    self.pick(0, 'later')
                f.act(0, 'dismiss', None)
                at, closed = list(f.valley_fox.pos), f.now
                self.assertLess(dist(at, f.players[0]['pos']), 40)
                while dist(f.valley_fox.pos, f.players[0]['pos']) < 230:
                    was = list(f.valley_fox.pos)
                    f.tick(.1)
                    if f.now-closed < 2.5:
                        self.assertEqual(at, f.valley_fox.pos)
                    self.assertLess(dist(was, f.valley_fox.pos), 12)  # it walks
                    self.assertFalse(f.banter or any(f.speech), f.now-closed)
                    self.assertLess(f.now, closed+20)

    def loaded(self, stroke):
        """Saved and loaded at the page of the morning (stroke: a second after they chose to), with news waiting."""
        self.setUp()
        self.to_choice()
        self.win()
        self.f.mate_grew('cyndaquil', 'quilava')
        self.f.close_result(0)
        self.run_for(.3)
        self.close()
        self.run_for(V.FADE_END+4)
        self.assertEqual(V.DAWN, self.f.panel[0][0])
        if stroke:
            self.pick(0, 'pet')
            self.run_for(1)
        self.save_and_load()
        self.f.news_from = self.f.news_next = self.f.calm = 0
        self.assertTrue(self.f.mate_news)
        self.assertGreater(self.away(), 300)  # it is at the grave again

    def save_and_load(self):
        room = Room()
        room.saved_keys = [saves.digest('one'), saves.digest('two')]
        self.game.field = self.f
        room.game = self.game
        data = json.loads(json.dumps(saves.snapshot(room)))
        data['keys'] = room.saved_keys
        with tempfile.TemporaryDirectory() as folder:
            back = Room()
            back.path = Path(folder)/'save.gz'
            back.path.write_bytes(gzip.compress(json.dumps(data).encode()))
            self.assertTrue(saves.restore(back, 'one'))
        self.game, self.f = back.game, back.game.field
        self.f.offline = [False, False]

    def away(self):
        return dist(self.f.valley_fox.pos, self.f.players[0]['pos'])

    def comes_and_is_stroked(self):
        """It runs up without a jump, is stroked, and they are asked again; nobody has other news meanwhile."""
        self.run_for(.1)  # the first step after loading is a longer one
        f, start, stroked = self.f, self.f.now, 0
        while not f.panel[0]:
            was = list(f.valley_fox.pos)
            f.tick(.1)
            self.assertLess(f.now, start+20)
            self.assertLess(dist(was, f.valley_fox.pos), 14)
            self.assertFalse(f.banter or any(f.speech))
            pet = f.trip_view(0)['valley'].get('pet')
            said = bool(f.notices[0] and f.notices[0][1] == V.PET_JOINED)
            self.assertEqual(bool(pet), said)  # not said while it is still on its way
            if pet and pet[1] < 4:
                self.assertLess(self.away(), 66)
                stroked += .1
        self.assertGreater(stroked, 3)
        self.assertEqual(V.DAWN, f.panel[0][0])

    def test_loaded_while_the_page_was_open(self):
        self.loaded(False)
        f = self.f
        for _ in range(30):
            f.tick(.1)
            self.assertFalse(f.banter or any(f.speech))
            if f.panel[0]:
                break
        self.assertEqual(V.DAWN, f.panel[0][0])
        self.pick(0, 'pet')  # at once, while it is still far away
        self.comes_and_is_stroked()

    def test_loaded_while_it_was_stroked(self):
        self.loaded(True)
        self.comes_and_is_stroked()
        self.pick(0, 'later')
        self.run_for(.2)
        self.assertNotIn(V.STROKED, self.f.seen[0])

    def test_loaded_while_it_was_asked_again(self):
        """The second question was open when the game was closed: it was never asked again."""
        for answer in ('later', 'dismiss', 'join'):
            with self.subTest(answer):
                self.loaded(True)
                self.comes_and_is_stroked()
                self.save_and_load()
                self.assertFalse(self.f.panel[0])
                self.comes_and_is_stroked()
                self.save_and_load()
                self.comes_and_is_stroked()
                if answer == 'dismiss':
                    self.close()
                else:
                    self.pick(0, answer)
                self.run_for(.3)
                self.assertEqual(answer == 'join', self.f.shared_story_claimed(V.FOX))
                self.assertNotIn(V.STROKED, self.f.seen[0])
                self.save_and_load()
                self.run_for(30)
                self.assertFalse(any(p and p[0] == V.DAWN for p in self.f.panel))

    def test_who_walks_on_while_it_is_stroked_is_told_again(self):
        """It came after them and the hearts began anew, but nothing was said a second time."""
        self.setUp()
        f = self.f
        self.to_choice()
        self.win()
        f.close_result(0)
        self.run_for(.3)
        self.close()
        self.run_for(V.FADE_END+4)
        self.pick(0, 'pet')
        self.assertEqual(V.PET_JOINED, f.notices[0][1])
        self.run_for(2)
        first = f.notices[0][0]
        x, y = cell(f.players[0]['pos'])
        f.players[0]['pos'] = center(x+5, y)
        for _ in range(60):
            f.tick(.1)
            pet = f.trip_view(0)['valley'].get('pet')
            if pet and pet[1] < 1 and f.now-first > 2.5:
                break
        else:
            self.fail('it did not come after them')
        self.run_for(.2)
        self.assertEqual(V.PET_JOINED, f.notices[0][1])
        self.assertGreater(f.notices[0][0], first+2)


class BothStroke(Village):
    def morning(self, *places):
        self.setUp()
        f = self.f
        self.to_choice()
        self.win()
        for i in (0, 1):
            f.close_result(i)
        self.run_for(.3)
        self.close()
        self.run_for(V.FADE_END+4)
        for i, at in enumerate(places):
            f.players[i]['pos'] = center(*at)  # the pages stay open
        self.assertEqual([V.DAWN]*2, [p and p[0] for p in f.panel])

    def strokes(self, order, gap):
        """Seconds each was stroked, with Ninetales beside them, before anybody was asked again; and who was told."""
        f, had, told = self.f, [0, 0], set()
        self.pick(order[0], 'pet')
        start, second = f.now, True
        while second or not any(f.panel):
            if second and f.now-start >= gap:
                self.pick(order[1], 'pet')
                second = False
            f.tick(.1)
            self.assertLess(f.now, start+30)
            pet = f.trip_view(0)['valley'].get('pet')
            for i in (0, 1):
                near = dist(f.valley_fox.pos, f.players[i]['pos'])
                had[i] += .1*bool(pet and pet[1] < 4 and near < 67)
                if f.notices[i] and f.notices[i][1] in (V.PET_JOINED, V.PET_BOTH):
                    told.add(i)
        self.run_for(1)
        self.assertEqual([V.DAWN]*2, [p and p[0] for p in f.panel])  # both are asked, at about the same time
        return had, told

    def test_it_comes_to_both_before_they_are_asked(self):
        for order in ((0, 1), (1, 0)):
            for gap in (0, .5, 2):
                with self.subTest(order=order, gap=gap):
                    self.morning((28, 34), (39, 34))
                    had, told = self.strokes(order, gap)
                    self.assertGreater(min(had), 3, had)
                    self.assertEqual({0, 1}, told)

    def test_a_lost_connection_does_not_cost_the_question(self):
        """Away for some seconds after the stroking, nobody was asked any more."""
        for read in (0, 30):  # seconds with a page open before
            for away in (1, 6, 40):
                with self.subTest(read=read, away=away):
                    self.morning((30, 35), (39, 34))
                    f = self.f
                    f.act(1, 'dismiss', None)
                    self.pick(0, 'pet')
                    self.run_for(1)
                    if read:
                        f.open_talk(0, V.ALU)
                        for _ in range(read*10):
                            f.pressed_at[:] = [f.now, f.now]
                            f.tick(.1)
                    f.offline[0] = True
                    self.run_for(away)
                    f.offline[0] = False
                    f.act(0, 'dismiss', None)
                    for _ in range(200):
                        f.pressed_at[:] = [f.now, f.now]
                        f.tick(.1)
                        if f.panel[0] and f.panel[0][0] == V.DAWN:
                            break
                        f.act(0, 'dismiss', None)  # another word
                    self.assertEqual(V.DAWN, f.panel[0] and f.panel[0][0])
                    f.act(0, 'dismiss', None)
                    for _ in range(200):
                        f.tick(.1)
                        self.assertNotEqual(V.DAWN, f.panel[0] and f.panel[0][0])  # once

    def test_side_by_side_it_is_one_moment(self):
        self.morning((30, 35), (31, 35))
        self.run_for(5)  # it has come to one of them
        began = self.f.now
        had, told = self.strokes((0, 1), 0)
        self.assertGreater(min(had), 3)
        self.assertEqual({0, 1}, told)
        self.assertLess(self.f.now-began, 6)


class SameKeys(Village):
    def test_ninetales_has_the_same_keys_at_dawn_and_at_the_grave(self):
        """E stroked it at dawn and invited it at the grave: who only wanted to stroke it had it in the team."""
        f = self.f
        f.flags.update({V.FOX: V.STOP, V.FADE: 'done', V.DAY: '0'})
        pages = {}
        for key in (V.DAWN, V.FOX):
            f.tide_open(0, key)
            pages[key] = [cmd for cmd, _ in f.actions(0)['buttons']]
        self.assertEqual(['pet', 'join', 'later'], pages[V.DAWN])
        self.assertEqual(pages[V.DAWN], pages[V.FOX])


class SameWays(Village):
    def test_together_has_one_place_in_every_battle(self):
        """Alone "together" was E at Ninetales and Q at Gengar."""
        import re
        f = self.f
        for solo, want in ((True, ['fight', 'coop']), (False, ['coop', 'fight'])):
            f.solo = solo
            self.assertEqual(want, [cmd for cmd, _ in f.fight_buttons(0)])
            self.assertEqual(want, [c for c, _ in f.battle_buttons(0, dict(SPOTS[V.FOX])) if c in want])
        for path in (Path(valley.__file__).parent).glob('*.py'):  # nobody writes an order of their own
            for line in path.read_text('utf-8').splitlines():
                if re.search(r"\['coop', ", line):
                    self.assertTrue('ways' in line, (path.name, line))


class WayOn(Village):
    def test_the_news_the_journal_and_the_path_name_one_way(self):
        """The news said north, where a broken bridge is; the journal named a tunnel, and the sign beside it a cave."""
        from stories.story_order import STAGES
        news = str(next(stage.news for stage in STAGES if Z('mist_pines') in stage.zones))
        for flags in ({V.FOX: V.STOP, V.FADE: 'done', V.DAY: '0'}, {V.FOX: V.LEAVE, V.DAY: '0'}):
            with self.subTest(flags):
                self.setUp()
                f = self.f = game(5)
                f.flags.update(flags)
                self.put(0, 26, 33)
                self.assertIn(Z('mist_pines'), f.story_regions())
                goal = f.view(0)['goal']
                self.assertEqual((V.TRACK, VALLEY), (goal['id'], goal['z']))
                self.assertNotIn('via', goal)
                s = SPOTS[V.TRACK]
                self.assertEqual((s['x'], s['y']), (goal['x'], goal['y']))
                for text in (news, str(goal['hint'])):
                    self.assertIn(s['name'], text)
                    self.assertIn('雾松林', text)
                    self.assertIn('西边', text)
                    self.assertNotIn('北', text)
                self.assertLess(s['x'], min(x for x, y in V.VILLAGE['houses']))  # west of the village
                self.assertTrue(f.valley_visible(V.TRACK))

    def test_before_the_choice_no_path_is_named(self):
        self.assertIsNone(self.f.valley_way_on(0, Z('mist_pines')))


class Ground(Village):
    def reach(self, start):
        walls, todo, seen = self.f.valley_walls(), deque([start]), {start}
        while todo:
            for q in neighbours(*todo.popleft()):
                if q not in seen and clear(center(*q), VALLEY, walls):
                    seen.add(q)
                    todo.append(q)
        return seen

    def test_houses_and_ruins_leave_every_place_reachable(self):
        f, start = self.f, sign_landing(VALLEY)
        whole = self.reach(start)
        f.flags['village'] = V.STOP
        ruined = self.reach(start)
        # Without houses there are only more ways to walk; the foundations never lock anyone in.
        self.assertLessEqual(whole, ruined)
        self.assertLessEqual({q for n in range(len(V.DOORS))
                              for q in V.house_cells(n)-V.ruin_cells(n)}, ruined)
        for seen in (whole, ruined):
            for g in GATES[VALLEY]:
                self.assertIn((g['x'], g['y']), seen)
            for key in V.SPOT_KEYS-{V.FOX}:
                s = SPOTS[key]
                self.assertTrue({(s['x'], s['y']), *neighbours(s['x'], s['y'])} & seen, key)
        for at in (V.MOUTH, V.FOX_MOUTH, V.GRAVE_STAND, V.FOX_GRAVE, V.TRACK_STAND, *V.STROLL):
            self.assertIn(at, whole)
        self.assertFalse([q for q in SITES[VALLEY] if V.inside(q)])

    def test_spots_stay_where_they_were_drawn(self):
        for n, (x, y) in enumerate(V.VILLAGE['houses']):
            self.assertEqual((x, y+1), (SPOTS[V.DOORS[n]]['x'], SPOTS[V.DOORS[n]]['y']))
        for key, at in ((V.WELL, 'well'), (V.GRAVE, 'grave'), (V.GUEST, 'bench'),
                        (V.TRACK, 'track'), (V.KIDS, 'stone')):
            self.assertEqual(V.VILLAGE[at], (SPOTS[key]['x'], SPOTS[key]['y']))
        self.assertEqual(V.FOX_MOUTH, (SPOTS['village']['x'], SPOTS['village']['y']))


class Saves(Village):
    def reload(self):
        with tempfile.TemporaryDirectory() as folder:
            old, new = Room(), Room()
            old.path = new.path = Path(folder)/'room.json.gz'
            old.game, old.tokens = self.game, ['a', 'b']
            saves.checkpoint(old)
            self.assertTrue(saves.restore(new, 'a'))
            self.game, self.f = new.game, new.game.field
            self.f.offline = [False, False]

    def test_only_who_stroked_it_is_asked_again(self):
        """Loading makes one record of both: the friend was taken for somebody who had stroked it too."""
        for seat in (0, 1):
            with self.subTest(seat):
                self.setUp()
                f = self.f
                f.flags.update({V.FOX: V.STOP, V.FADE: 'done', V.DAY: str(f.life.day(f.now))})
                f.seen[seat][V.STROKED] = 1
                self.reload()
                self.assertEqual([seat == 0, seat == 1], [V.STROKED in seen for seen in self.f.seen])

    def test_old_choices_load_into_the_matching_stage(self):
        f = self.f
        for flags, bond, phase in (({'village': '散去幻境', 'well': 'x', 'flowers': 'x'}, False,
                                    'ruin'), ({'village': '保留幻境'}, False, 'ruin'),
                                   ({'village': '保留幻境', V.REST: '1'}, False, 'ruin'),
                                   ({'village': '保留幻境', V.DAY: '-9'}, False, 'rest'),
                                   ({}, True, 'ruin'), ({'well': 'x'}, False, 'live')):
            self.setUp()
            self.f.flags.update(flags)
            if bond:
                self.f.add_mon(1, dict(member('vulpix', 9, VALLEY), form='ninetales',
                                       bond='village'))
            self.reload()
            self.assertEqual(phase, self.f.valley_phase(), flags)
            self.assertEqual('village' in flags or bond, self.f.open_track('village'))
            if bond:
                self.assertFalse(self.f.valley_visible(V.FOX))
        self.assertIsNotNone(f)

    def test_a_damaged_day_still_loads_and_is_sent(self):
        for end in ({V.FOX: V.LEAVE}, {V.FOX: V.STOP, V.FADE: 'done'}):
            for day in ('--5', '²', '', 'x', 7, -1, 1.5, float('inf'), None, [], {}):
                with self.subTest(end=end, day=day):
                    self.setUp()
                    self.f.flags.update({**end, V.DAY: day})
                    self.reload()
                    self.put(0, 28, 33)
                    self.assertGreaterEqual(self.f.valley_days(), 0)
                    self.assertIn(self.f.valley_phase(), ('kept', 'rest', 'ruin'))
                    self.assertTrue(self.f.trip_view(0)['valley'])

    def test_an_old_kept_village_can_still_invite_the_fox(self):
        """An old save that kept the village and won without inviting: Ninetales is still there,
        can come along, and there is only one.
        """
        self.f.flags['village'] = '保留幻境'
        self.f.seen[0][V.FOX] = '胜利'
        self.reload()
        self.reload()
        f = self.f
        self.open(0, V.FOX)
        self.pick(0, 'join')
        self.assertEqual(['ninetales'], [m['form'] for m in f.books[0] if m.get('bond') == V.FOX])
        self.assertTrue(f.shared_story_claimed(V.FOX))
        self.reload()
        self.assertEqual('ruin', self.f.valley_phase())
        self.assertFalse(self.f.valley_visible(V.FOX))

    def test_a_player_saved_inside_a_house_gets_out(self):
        self.put(0, *V.VILLAGE['houses'][1])
        self.reload()
        self.assertNotIn(cell(self.f.players[0]['pos']), self.f.walls(0, VALLEY))

    def test_leaving_after_the_win_replays_the_farewell(self):
        self.to_choice()
        self.win()
        self.reload()
        self.assertEqual('farewell', self.f.valley_phase())
        for i in (0, 1):
            self.put(i, 26, 33)
        self.run_for(.3)
        self.assertEqual(V.FAREWELL, self.f.panel[0][0])


class Tables(unittest.TestCase):
    def test_cards_only_use_known_flags(self):
        known = {v for k, v in vars(V).items() if k.isupper() and isinstance(v, str)}
        for key, card in V.CARDS.items():
            self.assertIn(key, SPOTS)
            self.assertEqual({'name', 'look', 'zone', 'line', 'moments'}, set(card))
            for row in card['moments']:
                self.assertIn(row[0], known)
        self.assertEqual([], STEPS['village'])
        self.assertEqual(1, sum(t[0] == 'village' for t in TRACKS))
        self.assertIn('village', MAPS[VALLEY])


class NewsOfTheRoad(Story):
    def test_the_open_road_waits_for_the_question_after_petting(self):
        for self.solo in (True, False):
            with self.subTest(solo=self.solo):
                self.setUp()
                f = self.f
                f.tide_story['active'] = True
                self.to_choice()
                self.win()
                f.close_result(0)
                self.run_for(.3)
                self.close()
                self.run_for(6+V.FADE_END)
                for i in self.seats()[1:]:
                    f.act(i, 'dismiss', None)
                self.run_for(9)
                told = hear(f)
                self.pick(0, 'pet')
                self.run_for(3.7)
                self.assertEqual(V.DAWN, f.panel[0][0])
                self.assertEqual([], told)
                self.close()
                self.run_for(6)
                self.assertEqual(1, len(told))


if __name__ == '__main__':
    unittest.main()
