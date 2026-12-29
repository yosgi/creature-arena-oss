""""Count to ten" in the misty pines: the stolen journal, three rounds of hide and seek, the
playful battle, counting together, both endings, another round, and new and old saves.
"""
import json
import re
import tempfile
import unittest
from pathlib import Path

from activities.life import HOUR
from field.beside import covers
from rooms.room import Room
from rooms.sending import Sending
from rooms.session import Adventure
from reading import read_all
from stories import school
from stories.pines_folk import SHAN
from stories.school import (
    BELL, BLUE_DOOR, BOARD, CARDS, COUNTED, DESKS, DONE, EARS_TALK, END, END_DAY, FOREST, FOUND,
    FRAME_X, GHOST, HAUNT, HOME_TALK, KEEPER, LIGHT, PHOTO, PLAYED, SCHOOL, SHUT, SPOT_KEYS,
    LAST_LEFT, NORTH, NORTH_TALK, START, STAY, STOLEN_TALK, SWING, TOGETHER, TREE,
)
from test_story_order import hear
from world.places import SPOTS, TRACKS
from world.regions import GATES, MAPS, PASSABLE, Z, center, route

from test_saves import restored, room

ELSEWHERE = Z('windmill_meadow')
ROOT = Path(__file__).parents[1]


def ready(f):
    f.tide_story.update(active=True, accepted=True, met=True, heard=True, choice=['keep', 'keep'],
                        opening=[True, True])
    for i in (0, 1):
        f.panel[i] = None


class Helpers(unittest.TestCase):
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

    def alone(self):
        self.g = self.game(solo=True)
        self.f = self.g.field

    def put(self, i, xy, z=SCHOOL):
        self.f.stop(i)
        self.f.players[i].update(region=z, pos=center(*xy))
        self.f.grace[i] = self.f.now+999

    def at(self, i, key):
        self.put(i, (SPOTS[key]['x'], SPOTS[key]['y']), SPOTS[key]['z'])

    def tick(self, seconds=.2):
        for _ in range(max(1, round(seconds/.1))):
            self.f.tick(.1)

    def shut(self):
        for i in (0, 1):
            if self.f.panel[i]:
                self.f.act(i, 'dismiss', None)

    def panel(self, i):
        return self.f.panel[i][0] if self.f.panel[i] else None

    def touch(self, i, key):
        self.at(i, key)
        self.f.act(i, 'site', key)
        return self.f.actions(i) if self.f.panel[i] else None

    def pick(self, i, cmd):
        a = self.f.actions(i)
        self.assertIn(cmd, dict(a['buttons']), a['text'])
        self.f.act(i, 'resolve', [a['ticket'], cmd])

    def view(self, i=0):
        return self.f.view(i)['trip']['school']

    def seats(self):
        return (0,) if self.f.solo else (0, 1)

    def steal(self):
        for i in self.seats():
            self.put(i, (BLUE_DOOR[0]+i, BLUE_DOOR[1]+2), FOREST)
        self.tick(7)
        self.shut()

    def find_desk(self, i=0):
        self.touch(i, DESKS[self.f.school_where()[0]])
        self.tick(4)

    def frame_cells(self):
        x = FRAME_X[self.f.school_where()[1]]
        return [x-40, 9*24+8], [x+40, 9*24+8]

    def find_frame(self):
        for i, pos in zip(self.seats(), self.frame_cells()):
            self.put(i, (29, 9))
            self.f.players[i]['pos'] = list(pos)
        self.tick(3.4)
        self.tick(4)

    def find_shadow(self):
        for i in self.seats():
            self.put(i, (21, 4))  # it hides with somebody who is inside
        seat = self.f.school_haunted()
        self.put(seat, (22, 4))
        if not self.f.solo:
            self.put(1-seat, (21, 4))
        self.tick(4)
        self.shut()
        self.at(seat, LIGHT)
        self.tick(4.5)

    def finds(self):
        self.steal()
        self.find_desk()
        self.find_frame()
        self.find_shadow()

    def duel(self, outcome='A'):
        self.touch(0, GHOST)
        self.pick(0, 'fight')
        self.f.finish_trial(self.f.fights[0], outcome)
        if self.f.results[0]:
            self.f.close_result(0)

    def count(self):
        for i in self.seats():
            self.touch(i, GHOST)
        self.pick(0, 'count')
        if not self.f.solo:
            self.pick(1, 'count')
        self.tick(school.SCENES['hug']+.2)

    def finish(self, end=TOGETHER):
        self.finds()
        self.duel()
        self.count()
        for i in self.seats():
            self.pick(i, end)
        self.settle()

    def settle(self):
        """Watch the goodbye, close the card of the new friend and read about the drawing."""
        self.tick(7.5)
        self.f.gains = [None, None]
        self.tick(.5)
        self.shut()


class Opening(Helpers):
    def test_door_stays_shut_until_the_notebook_is_taken(self):
        self.put(0, (34, 25), FOREST)
        self.tick()
        self.assertNotIn(START, self.f.flags)
        gate = next(g for g in GATES[FOREST] if g['to'] == SCHOOL)
        self.f.cross(0, gate)
        self.assertEqual(self.f.players[0]['region'], FOREST)
        self.tick()
        self.assertIn('推不开', self.f.actions(0)['text'])
        read_all(self.f)
        self.put(1, (33, 25), FOREST)
        self.tick(1)
        self.shut()  # the friend has heard the counting as well
        self.steal()
        read_all(self.f)
        self.tick(.1)
        self.shut()
        self.f.cross(0, gate)
        self.assertEqual(self.f.players[0]['region'], SCHOOL)

    def test_theft_holds_both_then_talks_and_never_removes_data(self):
        f = self.f
        f.keep(0, 'x', '旧的一页', '还在')
        before = json.dumps([f.keepsakes, f.log[0][:1], [sorted(s) for s in f.signs]],
                            ensure_ascii=False)
        for i in (0, 1):
            self.put(i, (BLUE_DOOR[0]+i, BLUE_DOOR[1]+2), FOREST)
        self.tick()
        self.assertEqual(self.view()['scene']['kind'], 'theft')
        at = f.players[0]['pos'][:]
        f.act(0, 'axis', [1, 0])
        self.tick(1)
        self.assertEqual(f.players[0]['pos'], at)
        self.tick(6)
        self.assertEqual([self.panel(0), self.panel(1)], [STOLEN_TALK]*2)
        self.assertIn('小青：「我的手记！」', f.actions(0)['text'])
        self.assertTrue(self.view()['stolen'])
        self.assertEqual(json.dumps([f.keepsakes, f.log[0][:1], [sorted(s) for s in f.signs]],
                                    ensure_ascii=False), before)

    def test_leaving_gives_the_notebook_back_per_player(self):
        self.steal()
        self.put(0, (30, 24), ELSEWHERE)
        self.tick()
        self.assertFalse(self.view(0)['stolen'])
        self.assertTrue(self.view(1)['stolen'])
        self.assertIn('飞回', self.f.notices[0][1])
        self.put(0, (30, 24), FOREST)
        self.tick()
        self.assertTrue(self.view(0)['stolen'])
        self.assertIn('又把手记叼走', self.f.notices[0][1])

    def test_travel_menu_and_goal_keep_working_while_it_is_stolen(self):
        self.steal()
        f = self.f
        self.assertEqual(f.goal(0)['id'], GHOST)
        self.assertEqual(f.goal(0)['z'], SCHOOL)
        self.put(0, (30, 24), ELSEWHERE)
        self.assertNotEqual((f.goal(0) or {}).get('id'), GHOST)
        for i in (0, 1):
            self.assertTrue(f.view(i)['trip']['log'])


class Hides(Helpers):
    def test_between_two_rows_the_desk_with_the_eyes_counts(self):
        f = self.f
        for wild, at in ((4, (15, 12)), (1, (15, 12)), (1, (15, 11))):
            with self.subTest(wild=wild, at=at):
                f.school_where = lambda wild=wild: (wild, 1)
                caught = []
                f.school_caught = lambda kind, i, **k: caught.append(k['desk'])
                self.put(0, at)
                f.school_slap(0, 1)
                self.assertEqual([wild], caught)
        self.put(0, (15, 12))
        f.school_where = lambda: (0, 1)
        for face, desk in ((0, 4), (4, 1)):
            f.players[0]['face'] = face
            f.school_slap(0, 1)
            self.assertEqual(desk, f.school_marks['dust'][1])

    def test_whoever_talks_with_shade_outside_stands_beside_it(self):
        f, s = self.f, SPOTS[KEEPER]
        f.school_stage = lambda: STAY
        self.put(0, (s['x'], s['y']+1), s['z'])
        self.put(1, (s['x']+4, s['y']+2), s['z'])
        f.open_talk(0, KEEPER)
        self.tick(3)
        self.assertEqual(KEEPER, f.panel[0][0])
        u, v = center(s['x'], s['y'])
        self.assertFalse(covers(f.players[0]['pos'], (u-14, v-34, u+14, v+8)), f.players[0]['pos'])

    def test_the_window_speaks_of_the_night_by_night(self):
        self.f.school_stage = lambda: TOGETHER
        for hour, word in ((12, '太阳'), (23, '月光')):
            self.f.life.offset = hour*HOUR-self.f.now
            self.assertIn(word, self.f.school_window())

    def test_looking_around_indoors_has_an_answer(self):
        self.put(0, (15, 12))
        self.f.notices[0] = None
        self.f.act(0, 'search', None)
        self.assertTrue(self.f.notices[0][1])

    def test_only_the_laughing_desk_counts(self):
        self.steal()
        right = self.f.school_where()[0]
        self.assertIsNone(self.touch(0, DESKS[(right+1) % 6]))
        self.assertEqual(self.view()['marks']['dust'][1], (right+1) % 6)
        self.assertEqual(self.f.school_finds(), 0)
        self.find_desk(1)
        self.assertEqual(self.f.school_finds(), 1)
        self.assertEqual(self.view()['lamps'], 1)

    def test_portrait_needs_one_on_each_side(self):
        self.steal()
        self.find_desk()
        left, right = self.frame_cells()
        for i in (0, 1):
            self.put(i, (29, 9))
            self.f.players[i]['pos'] = left[:]
        self.tick(2.5)
        self.assertEqual(self.f.school_finds(), 1)
        self.f.players[1]['pos'] = right[:]
        self.tick(2)
        self.assertEqual(self.f.school_finds(), 2)

    def test_portrait_alone_gets_help_from_the_lead(self):
        for solo in (True, False):
            self.g = self.game(solo=solo)
            self.f = self.g.field
            self.steal()
            self.find_desk()
            if not solo:
                self.put(1, (30, 24), ELSEWHERE)
            self.put(0, (29, 9))
            self.f.players[0]['pos'] = list(self.frame_cells()[0])
            self.tick(1)
            seat, x, y = self.view()['lure']
            self.assertEqual(seat, 0)
            self.assertGreater(x, FRAME_X[self.f.school_where()[1]])
            self.tick(3)
            self.assertEqual(self.f.school_finds(), 2, solo)

    def test_only_the_partner_is_told_about_the_ears(self):
        self.steal()
        self.find_desk()
        self.find_frame()
        self.shut()
        f, seat = self.f, self.f.school_haunted()
        self.put(seat, (22, 4))
        self.put(1-seat, (21, 4))
        f.notices[seat] = f.school_told = None
        self.tick(3)
        self.assertEqual(self.panel(1-seat), EARS_TALK)
        self.assertIsNone(self.panel(seat))
        self.assertFalse(f.notices[seat])
        self.assertIn('问问同伴', f.goal(seat)['name'])
        self.at(seat, LIGHT)
        self.tick(1)
        self.assertEqual(f.school_finds(), 2)
        self.shut()
        self.tick(.3)
        self.assertEqual(f.school_finds(), 3)

    def test_solo_shadow_uses_the_lead(self):
        self.alone()
        self.steal()
        self.find_desk()
        self.find_frame()
        self.tick(3)
        self.assertIn('bark', self.view()['marks'])
        self.at(0, LIGHT)
        self.tick(.3)
        self.assertEqual(self.f.school_finds(), 3)

    def test_last_room_opens_after_three_finds(self):
        self.steal()
        inside, corridor = center(38, 9), center(37, 4)
        self.assertFalse(route(corridor, inside, SCHOOL, True, self.f.walls(0, SCHOOL)))
        self.assertTrue(self.f.school_visible(SHUT))
        self.find_desk()
        self.find_frame()
        self.find_shadow()
        self.assertTrue(route(corridor, inside, SCHOOL, True, self.f.walls(0, SCHOOL)))
        self.assertFalse(self.f.school_visible(SHUT))
        self.assertTrue(all(self.f.school_visible(k) for k in (GHOST, BOARD, PHOTO)))


class Count(Helpers):
    def test_no_outcome_blocks_the_count(self):
        for outcome in ('A', 'B', 'draw', 'retreat', 'error'):
            self.g = self.game()
            self.f = self.g.field
            self.finds()
            self.duel(outcome)
            self.assertEqual(self.f.school_stage(), 'play', outcome)
            self.assertNotIn(DONE, self.f.flags)
            self.count()
            self.assertEqual(self.f.school_stage(), 'choice', outcome)

    def test_two_presses_inside_the_window(self):
        self.finds()
        self.duel()
        f = self.f
        for i in (0, 1):
            self.touch(i, GHOST)
        self.pick(0, 'count')
        self.assertNotIn(COUNTED, f.flags)
        self.tick(9)
        self.assertNotIn(COUNTED, f.flags)
        self.pick(1, 'count')
        self.assertNotIn(COUNTED, f.flags)
        self.tick(3)
        self.touch(0, GHOST)
        self.pick(0, 'count')
        self.assertIn(COUNTED, f.flags)
        self.assertFalse(self.view()['stolen'])
        self.assertTrue(self.view()['page'])
        self.assertEqual(self.view()['scene']['kind'], 'hug')
        self.tick(school.SCENES['hug']+.2)
        self.assertEqual([self.panel(0), self.panel(1)], [HOME_TALK]*2)

    def test_who_reads_along_counts_too(self):
        for presser in (0, 1):
            self.setUp()
            self.finds()
            self.duel()
            for i in (0, 1):
                self.at(i, GHOST)
            self.touch(0, GHOST)
            self.tick(.2)
            self.assertEqual(0, self.f.listen[1])
            self.f.act(presser, 'resolve', [self.f.panel[presser][1], 'count'])
            self.assertIn(COUNTED, self.f.flags, presser)

    def test_idle_partner_cannot_block(self):
        self.finds()
        self.duel()
        self.put(1, (4, 11))
        self.touch(0, GHOST)
        self.pick(0, 'count')
        self.tick(9)
        self.touch(0, GHOST)
        self.pick(0, 'alone')
        self.assertIn(COUNTED, self.f.flags)

    def test_alone_when_partner_is_away_or_solo(self):
        self.finds()
        self.duel()
        self.put(1, (30, 24), ELSEWHERE)
        self.touch(0, GHOST)
        self.pick(0, 'count')
        self.assertIn(COUNTED, self.f.flags)
        self.alone()
        self.finds()
        self.duel()
        self.count()
        self.assertIn(DONE, self.f.flags)

    def test_count_opens_the_path_and_the_mew_night(self):
        self.assertFalse(self.f.open_track(DONE))
        self.finds()
        self.duel()
        self.assertFalse(self.f.open_track(DONE))
        self.count()
        self.assertTrue(self.f.open_track(DONE))
        self.f.life.offset += (22-self.f.life.hour(self.f.now)) % 24*HOUR
        self.assertTrue(self.f.visible_spot(SPOTS['mew']))
        self.assertIn(DONE, [row[0] for row in TRACKS])


class Traveller(Helpers):
    """In both endings somebody with a pack appears on the blackboard, and is talked about."""

    def test_both_endings_end_with_the_drawing(self):
        for end, kind in ((TOGETHER, 'leave'), (STAY, 'sit')):
            for solo in (False, True):
                self.g = self.game(solo=solo)
                self.f = self.g.field
                self.finds()
                self.duel()
                self.count()
                self.assertFalse(self.view()['north'])
                for i in self.seats():
                    self.pick(i, end)
                self.assertEqual(kind, self.view()['scene']['kind'])
                self.assertTrue(self.view()['north'])
                self.assertIsNone(self.panel(0))
                self.tick(7.5)
                self.f.gains = [None, None]
                self.tick(.5)
                self.assertEqual([NORTH_TALK]*len(self.seats()), [self.panel(i) for i in self.seats()], (end, solo))
                self.assertIn('电龙的主人', self.f.actions(0)['text'])
                for i in self.seats():
                    self.assertEqual(end == STAY, school.STAYS in str(self.f.actions(i)), i)
                    self.assertEqual(end == STAY, bool(self.view(i).get('sits')), i)
                self.shut()
                self.tick(.3)
                self.assertNotIn('sits', self.view())  # read to the end: now it slips away

    def test_a_friend_outside_hears_that_it_stays_and_those_inside_read_it(self):
        self.finds()
        self.duel()
        self.count()
        self.pick(1, STAY)
        self.shut()
        self.put(1, (30, 24), ELSEWHERE)
        self.f.school_choose(0, STAY)
        self.tick(4)
        self.assertEqual(NORTH_TALK, self.panel(0))
        self.assertIn(school.STAYS, str(self.f.actions(0)))
        self.assertNotIn(school.STAYS, str(self.f.notices[0]))

    def test_the_voice_is_silent_once_ten_was_counted(self):
        self.finds()
        self.duel()
        self.assertEqual(9, self.view()['count'])
        self.count()
        self.assertEqual('choice', self.f.school_stage())
        self.assertEqual(0, self.view()['count'])
        self.assertTrue(self.f.bond_hush())

    def test_the_card_comes_first_and_nothing_is_lost(self):
        self.finds()
        self.duel()
        self.count()
        for i in (0, 1):
            self.pick(i, TOGETHER)
        self.tick(7.5)
        self.assertEqual('gengar', self.f.gains[0][2])
        for i in (0, 1):
            self.assertTrue(self.panel(i) == NORTH_TALK or self.f.owes(i, NORTH_TALK), i)

    def test_an_old_save_finds_it_at_the_board_once(self):
        f = self.f
        f.flags.update({START: '1', DONE: school.NOTE, COUNTED: '1', END: STAY, END_DAY: -1})
        self.touch(0, BOARD)
        self.assertEqual(NORTH_TALK, self.panel(0))
        self.assertIn(NORTH, f.flags)
        self.shut()
        self.touch(0, BOARD)
        self.assertEqual(BOARD, self.panel(0))

    def test_a_friend_outside_is_told_there_and_not_fetched(self):
        self.finds()
        self.duel()
        self.count()
        self.put(1, (30, 24), ELSEWHERE)
        self.shut()
        self.touch(0, GHOST)
        self.pick(0, STAY)
        self.assertNotIn(END, self.f.flags)  # asked, wherever they are
        self.assertIn('最后一间教室', self.f.notices[1][1])
        self.f.pressed_at = [self.f.now+9999, self.f.now-9999]  # but nobody waits for one who has gone to sleep
        self.pick(0, STAY)
        self.assertEqual(ELSEWHERE, self.f.players[1]['region'])
        self.assertEqual([0], self.f.school_scene['hold'])


class Friends(Helpers):
    """One of the two may be busy, asleep or somewhere else."""

    def doze(self, i):
        self.f.pressed_at[i] = self.f.now-9999
        self.f.pressed_at[1-i] = self.f.now+9999

    def test_the_theft_waits_for_free_hands_but_not_for_ever(self):
        for i in (0, 1):
            self.put(i, (BLUE_DOOR[0]+i, BLUE_DOOR[1]+2), FOREST)
        self.f.pressed_at = [self.f.now+9999]*2
        self.f.seen[1]['school_counting'] = self.f.seen[0]['school_counting'] = 1
        self.f.results[1] = dict(open=True)
        self.tick(1)
        self.assertNotIn(START, self.f.flags)
        self.f.results[1] = None
        self.tick(.3)
        self.assertIn(START, self.f.flags)
        self.assertEqual({0, 1}, set(self.f.school_scene['hold']))

    def test_nobody_waits_for_one_who_sleeps(self):
        self.finds()
        self.duel()
        self.touch(0, GHOST)
        self.doze(1)
        self.pick(0, 'count')
        self.tick(1)
        self.assertIn(COUNTED, self.f.flags)

    def test_the_page_of_one_who_sleeps_waits_for_the_last_scene(self):
        self.finds()
        self.duel()
        self.count()
        self.doze(1)
        self.f.panel[1] = None
        self.pick(0, STAY)
        self.tick(1)
        self.assertEqual('sit', self.f.school_scene['kind'])
        self.assertFalse(self.f.words[1] or self.f.panel[1])
        self.tick(6)
        self.assertIsNone(self.f.school_scene)
        self.assertTrue(self.f.words[1] or self.f.panel[1])

    def test_the_shadow_moves_to_somebody_inside(self):
        self.steal()
        self.find_desk()
        self.find_frame()
        for seat in (0, 1):
            self.f.flags[HAUNT] = str(seat)
            self.put(seat, (34, 25), FOREST)
            self.put(1-seat, (22, 4))
            self.assertEqual(1-seat, self.f.school_haunted())

    def test_both_press_different_answers_and_go_on(self):
        self.finds()
        self.duel()
        self.count()
        self.pick(0, TOGETHER)
        self.pick(1, STAY)
        self.tick(1)
        self.assertNotIn(END, self.f.flags)
        self.assertIsNone(self.f.school_scene)
        self.pick(1, TOGETHER)
        self.assertEqual(TOGETHER, self.f.flags[END])

    def test_the_count_waits_until_a_battle_is_over(self):
        self.finds()
        self.duel()
        self.touch(0, GHOST)
        self.put(1, (39, 13))
        self.f.results[1] = dict(open=True)
        self.f.pressed_at = [self.f.now+9999]*2
        self.f.school_ten(0)
        self.assertNotIn(COUNTED, self.f.flags)
        self.f.results[1] = None
        self.tick(.3)
        self.assertIn(COUNTED, self.f.flags)
        self.assertTrue(all(p['pos'][0] > LAST_LEFT for p in self.f.players))


class Endings(Helpers):
    def ghosts(self):
        return [(i, m) for i in (0, 1) for m in self.f.books[i] if m.get('bond') == GHOST]

    def test_both_must_agree_and_may_change(self):
        self.finds()
        self.duel()
        self.count()
        self.pick(0, TOGETHER)
        self.assertNotIn(END, self.f.flags)
        self.pick(1, STAY)
        self.assertNotIn(END, self.f.flags)
        self.pick(0, STAY)
        self.assertEqual(self.f.flags[END], STAY)
        self.assertFalse(self.ghosts())

    def test_together_joins_once_without_a_ball(self):
        balls = [b['balls'] for b in self.f.life.bags]
        self.finish(TOGETHER)
        self.assertEqual([0, 1], [seat for seat, _ in self.ghosts()])
        for _, mon in self.ghosts():
            self.assertEqual((mon['form'], mon['level']), ('gengar', school.LEVEL))
        self.assertEqual(balls, [b['balls'] for b in self.f.life.bags])
        for i in (0, 1):
            self.f.school_join(i)
        self.assertEqual(len(self.ghosts()), 2)
        self.assertFalse(self.f.school_visible(GHOST) or self.f.school_visible(KEEPER))
        self.assertIn('明天回来', self.touch(0, BOARD)['text'])

    def test_join_popup_waits_for_the_goodbye(self):
        f = self.f
        for interrupt in (False, True):
            f.flags[END] = STAY
            f.card_at = [0, 0]
            f.school_scene = f.gains[0] = f.gains[1] = None
            for i in (0, 1):
                f.books[i] = [m for m in f.books[i] if m.get('bond') != GHOST]
                f.seen[i].pop('caught:'+GHOST, None)
                f.players[i]['region'] = SCHOOL
            f.school_join(0)
            self.assertEqual(f.school_scene['kind'], 'leave')
            self.assertIsNone(f.gains[0])
            if interrupt:
                f.school_play('again', 1)
            self.tick(7.5)
            self.assertEqual(f.gains[0][2], 'gengar')

    def test_stay_then_play_again_and_invite_later(self):
        self.finish(STAY)
        f = self.f
        self.assertFalse(self.ghosts())
        for _ in range(4):
            self.touch(0, KEEPER)
            self.pick(0, 'again')
            hide = f.school_hide()
            self.assertIn(hide, (0, 1, 2))
            self.assertFalse(f.school_visible(KEEPER))
            (self.find_desk, self.find_frame, self.find_shadow)[hide]()
            self.tick(2)
            self.assertIsNone(f.school_round, hide)
            self.shut()
        self.assertEqual(f.flags[END], STAY)
        self.touch(1, KEEPER)
        self.pick(1, 'invite')
        self.assertEqual([i for i, _ in self.ghosts()], [0, 1])
        self.assertEqual(f.flags[END], TOGETHER)
        self.assertFalse(f.school_visible(KEEPER))

    def test_children_come_the_next_day_and_count_to_ten(self):
        self.finish(STAY)
        f = self.f
        self.put(0, (30, 22), FOREST)
        f.life.offset += (12-f.life.hour(f.now)) % 24*HOUR
        f.flags[END_DAY] = f.life.day(f.now)
        self.assertFalse(self.view()['kids'])
        f.life.offset += 24*HOUR
        self.assertTrue(self.view()['kids'])
        self.assertEqual(self.view()['count'], 10)
        self.assertIn('十！', self.touch(0, TREE)['text'])
        self.assertEqual(self.touch(0, SWING)['title'], '豆包')
        f.life.offset += 10*HOUR
        self.assertFalse(self.view()['kids'])

    def test_bell_is_silent_until_the_count(self):
        self.steal()
        self.assertIsNone(self.touch(0, BELL))
        self.assertIs(self.view()['marks']['bell'][1], False)
        self.f.flags.update({DONE: school.NOTE, END: STAY})
        self.touch(0, BELL)
        self.assertIs(self.view()['marks']['bell'][1], True)

    def test_ghost_rings_the_bell_when_it_comes_back(self):
        self.finish(TOGETHER)
        self.shut()
        seat = self.ghosts()[0][0]
        for i in (0, 1):
            self.put(i, (30, 24), ELSEWHERE)
        self.tick(6)
        self.f.results = [None, None]
        self.f.gains = [None, None]
        self.put(seat, (BLUE_DOOR[0], BLUE_DOOR[1]+4), FOREST)
        self.tick(.3)
        self.assertEqual(self.view(seat)['scene']['kind'], 'ring')


class Saves(Helpers):
    def reload(self, change=lambda f: None, fresh=True):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            ready(f)
            if not fresh:
                f.flags.update(self.f.flags)
                f.books, f.seen, f.party = self.f.books, self.f.seen, self.f.party
                for a, b in zip(f.players, self.f.players):
                    a.update(region=b['region'], pos=b['pos'][:])
            change(f)
            r.save()
            return restored(r.path).game.field

    def test_every_stage_survives_a_reload(self):
        for step in (self.steal, self.find_desk, self.find_frame, self.find_shadow, self.duel,
                     self.count):
            step()
            f = self.reload(fresh=False)
            self.assertEqual(f.school_stage(), self.f.school_stage())
            self.assertEqual(f.school_where(), self.f.school_where())
            self.assertIsNone(f.school_scene)
            self.assertEqual(f.players[0]['region'], self.f.players[0]['region'])

    def test_old_save_with_the_flag_only(self):
        f = self.reload(lambda f: f.flags.update({DONE: '阿影从最后一张课桌下钻了出来。放学小路通了。'}))
        self.assertEqual(f.school_stage(), 'choice')
        self.assertTrue(f.open_track(DONE))

    def test_old_win_can_still_take_the_ghost_along_or_leave_it(self):
        """An old save with a win but no invitation (a preview version read it as "stays to guard
        the door") can still choose either ending.
        """
        for flags in ({DONE: school.NOTE}, {DONE: school.NOTE, END: STAY, END_DAY: 1}):
            for cmd in (TOGETHER, STAY):
                f = self.reload(lambda f: f.flags.update(flags))
                self.assertEqual('choice', f.school_stage())
                for i in f.school_seats():
                    f.school_choose(i, cmd)
                self.assertEqual(cmd, f.school_stage())
                self.assertEqual(cmd == TOGETHER, f.shared_story_claimed(GHOST))
                self.assertEqual(2*(cmd == TOGETHER),
                                 sum(m.get('bond') == GHOST for b in f.books for m in b))

    def test_a_ghost_left_as_keeper_stays_the_keeper(self):
        f = self.reload(lambda f: f.flags.update({DONE: school.NOTE, COUNTED: '1', END: STAY,
                                                  END_DAY: 1}))
        self.assertEqual(STAY, f.school_stage())
        self.assertTrue(f.school_visible(KEEPER))

    def test_old_save_with_the_ghost_caught(self):
        from battle.encounter import member
        def caught(f):
            f.books[1].append(dict(member('gastly', 6, FOREST), form='gengar', bond=GHOST))
            f.seen[1]['caught:'+GHOST] = True
        f = self.reload(caught)
        self.assertEqual(f.school_stage(), TOGETHER)
        self.assertTrue(f.open_track(DONE))
        self.assertFalse(f.school_visible(KEEPER))

    def test_old_clues_just_start_the_story(self):
        f = self.reload(lambda f: f.flags.update(desk='x', photo='y'))
        self.assertEqual(f.school_stage(), 'quiet')

    def test_position_inside_the_new_building_is_moved(self):
        from world.regions import clear
        f = self.reload(lambda f: f.players[0].update(region=FOREST, pos=center(32, 15)))
        self.assertTrue(clear(f.players[0]['pos'], FOREST))


class Data(Helpers):
    def test_spots_reach_and_cards_follow_the_flags(self):
        start = center(5, 14)
        for k in SPOT_KEYS:
            s = SPOTS[k]
            here = start if s['z'] == SCHOOL else center(34, 25)
            self.assertTrue(route(here, center(s['x'], s['y']), s['z'], True), k)
        for card in CARDS.values():
            self.assertLessEqual({'name', 'look', 'zone', 'line', 'moments'}, set(card))
            for row in card['moments']:
                self.assertIn(len(row), (2, 3))
                self.assertIn(row[0], {START, *FOUND, COUNTED, END, PLAYED})

    def test_view_is_json_and_quiet_elsewhere(self):
        self.finds()
        for i in (0, 1):
            json.dumps(self.f.view(i))
        self.put(0, (30, 24), ELSEWHERE)
        self.assertEqual(set(self.view(0)), {'stolen', 'page'})


class DamagedSaves(Helpers):
    def test_an_ending_that_is_no_text_is_forgotten(self):
        for bad in (['stay'], {'stay': 1}, 3, 'nonsense', True):
            with self.subTest(bad=bad):
                self.f.flags.update({DONE: school.NOTE, COUNTED: '1', END: bad})
                self.assertFalse(self.f.school_over())
                self.f.load_school()
                self.assertNotIn(END, self.f.flags)
                self.assertEqual('choice', self.f.school_stage())
                self.f.view(0)


class Pages(Helpers):
    """What stays open while the story goes on, and what is read in which order."""
    STEPS = dict(
        quiet={}, hide0={START: '1'}, hide1={START: '1', FOUND[0]: '1'}, hide2={START: '1', FOUND[0]: '1', FOUND[1]: '1', HAUNT: '0'},
        last={START: '1', **{k: '1' for k in FOUND}}, play={START: '1', **{k: '1' for k in FOUND}, PLAYED: 'A'},
        choice={START: '1', **{k: '1' for k in FOUND}, PLAYED: 'A', COUNTED: '1', DONE: '1'},
        together={START: '1', **{k: '1' for k in FOUND}, PLAYED: 'A', COUNTED: '1', DONE: '1', END: TOGETHER, NORTH: '1'},
        stay={START: '1', **{k: '1' for k in FOUND}, PLAYED: 'A', COUNTED: '1', DONE: '1', END: STAY, NORTH: '1'})

    def step(self, name):
        for key in {k for flags in self.STEPS.values() for k in flags}:
            self.f.flags.pop(key, None)
        self.f.flags.update(self.STEPS[name])

    def message(self, i, language='en'):
        r = Room()
        r.game = self.g
        s = Sending.__new__(Sending)
        s.room, s.i, s.frame, s.client = r, i, None, type('Client', (), dict(language=language, closed=False))()
        return json.loads(json.dumps(s.message()))

    def test_every_page_survives_every_change_of_step(self):
        for solo in (True, False):
            self.g = self.game(solo)
            self.f = self.g.field
            for i in self.f.players:
                i.update(region=SCHOOL, pos=center(39, 13))
            opened = 0
            for key in sorted(school.STORY | {SHAN}):
                for first in self.STEPS:
                    self.step(first)
                    self.f.panel = [None, None]
                    self.f.open_talk(0, key)
                    self.message(0)
                    for then in self.STEPS:
                        with self.subTest(solo=solo, page=key, first=first, then=then):
                            self.step(then)
                            self.f.panel[0] = self.f.panel[0] or (key, self.f.ticket)
                            for i in (0,) if solo else (0, 1):
                                self.message(i)
                            opened += 1
            self.assertGreater(opened, 1000)

    def test_the_last_day_is_told_once(self):
        lines = [text for _, text in school.LAST_LINES[:2]]
        for first, then in ((BOARD, GHOST), (GHOST, BOARD)):
            for solo in (True, False):
                with self.subTest(first=first, solo=solo):
                    self.g = self.game(solo)
                    self.f = self.g.field
                    self.step('last')
                    self.put(1, (39, 13))
                    said = str(self.touch(0, first))
                    self.assertTrue(all(line in said for line in lines), said)
                    self.shut()
                    again = str(self.touch(0, then))
                    self.assertFalse(any(line in again for line in lines), again)
                    self.shut()
                    if not solo:  # the friend was in the room and read along
                        self.assertFalse(any(line in str(self.touch(1, then)) for line in lines))
                    else:
                        self.assertIn(lines[0], str(self.touch(0, first)))

    def test_nobody_hides_the_shadow_while_it_is_spoken_with(self):
        for step, key in (('last', GHOST), ('play', GHOST), ('choice', GHOST), ('choice', HOME_TALK)):
            for solo in (True, False):
                for places in (((40, 11), (40, 12)), ((40, 12), (40, 11)), ((41, 11), (40, 11))):
                    with self.subTest(step=step, key=key, solo=solo, places=places):
                        self.g = self.game(solo)
                        self.f = f = self.g.field
                        self.step(step)
                        for i, xy in enumerate(places):
                            self.put(i, xy)
                        f.act(0, 'site', GHOST) if key == GHOST else f.tide_open(0, key)
                        self.tick(4)
                        for p in f.players:
                            self.assertFalse(covers(p['pos'], school.SHADE.beside), p['pos'])
                        self.assertEqual(key, self.panel(0))
                        if step == 'last':  # and the buttons still work from there
                            self.pick(0, 'fight')
                            self.assertTrue(f.fights[0])

    def test_the_furniture_stands_out_of_every_way(self):
        """Every site and every place of a scene can still be walked to, and nobody is shut in."""
        self.step('last')
        walls = self.f.walls(0, SCHOOL)
        self.assertLessEqual(school.FURNITURE, walls)
        rows = MAPS[SCHOOL]['rows']
        for x, y in school.FURNITURE:
            self.assertIn(rows[y][x], PASSABLE, (x, y))
        painted = (ROOT/'web/rooms/old_school.js').read_text(encoding='utf-8').split('const STANDS = [')[1].split('\n]')[0]
        for name, x, y in re.findall(r"\['(\w+)', (\d+), (\d+)\]", painted):
            self.assertTrue((int(x), int(y)) in walls or rows[int(y)][int(x)] not in PASSABLE, name)
        free = {(x, y) for y, row in enumerate(rows) for x, c in enumerate(row) if c in PASSABLE}-walls
        seen, todo = {(5, 14)}, [(5, 14)]
        while todo:
            x, y = todo.pop()
            for q in ((x+1, y), (x-1, y), (x, y+1), (x, y-1)):
                if q in free and q not in seen:
                    seen.add(q)
                    todo.append(q)
        self.assertEqual(set(), free-seen)
        for x, y in ((SPOTS[k]['x'], SPOTS[k]['y']) for k in SPOT_KEYS if SPOTS[k]['z'] == SCHOOL):
            self.assertIn((x, y), seen)


class NewsOfTheRoad(Helpers):
    def test_the_open_road_waits_until_gengar_has_said_goodbye(self):
        for solo in (True, False):
            with self.subTest(solo=solo):
                self.g = self.game(solo)
                self.f = f = self.g.field
                for p in f.players:
                    p['region'] = FOREST
                f.tide_story['active'] = True
                self.finds()
                self.duel()
                self.count()
                told = hear(f)
                for i in self.seats():
                    self.pick(i, TOGETHER)
                while f.school_scene:
                    f.tick(.05)
                    self.assertFalse(f.school_scene and told)
                for _ in range(300):
                    f.tick(.05)
                    self.shut()
                self.assertEqual(1, len(told))


if __name__ == '__main__':
    unittest.main()
