"""Both trainers stay on one map and hear the story together."""
import dataclasses
import pickle
import unittest
from math import dist
from unittest import mock

from activities.mount_rules import NEED
from field.roads import inward
from field.signs import SIGN_REACH, sign_center
from field.together import AWAY
from field.wild import Field
from reading import hold
from stories import registry
from stories.lake import LAPRAS, NET
from stories.ranch import CALL, CHOICE, EVIDENCE, FRAUD
from test_exits import BAY, LAKE, MEADOW, RANCH, gate
from test_mounts import afloat, give, put, run
from world.places import SPOTS
from world.regions import GATES, OUTDOORS, Z, cell, center, clear


def game():
    return Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], False, seed=5)


# These talk of the call as of any talk; the farmer himself calls only whoever can see him.
anywhere = mock.patch.dict(registry.ONCE, {CALL: dataclasses.replace(registry.ONCE[CALL], near=None)})


class OneMap(unittest.TestCase):
    def start(self, gap):
        f = game()
        door = gate(RANCH, LAKE)
        put(f, 0, RANCH, door['x']-4, door['y'])
        put(f, 1, RANCH, door['x']-gap, door['y'])
        run(f, .1)
        return f

    def test_a_friend_nearby_comes_along(self):
        f = self.start(6)
        self.assertTrue(run(f, 4, axis=(1, 0), until=lambda: f.players[0]['region'] == LAKE))
        self.assertEqual(LAKE, f.players[1]['region'])

    def bar(self, f, i):
        return f.trip_view(i)['departing']

    def test_a_friend_far_away_is_told_and_comes_with_one_press(self):
        f = self.start(30)
        run(f, 2, axis=(1, 0))
        self.assertEqual([RANCH, RANCH], [p['region'] for p in f.players])
        self.assertIn('已经喊了', f.notices[0][1])
        # The stick is still held, and yet the trainer walked back; once released all is normal.
        self.assertGreater(f.back_until[0], 0)
        self.assertIsNone(self.bar(f, 0))
        told = self.bar(f, 1)
        self.assertIn('出发', told['text'])
        f = pickle.loads(pickle.dumps(f))  # the room went back a moment (rooms/rewind.py)
        f.act(1, 'along', [told['ticket']-1, True])  # an old answer
        self.assertEqual(RANCH, f.players[1]['region'])
        f.act(1, 'along', [told['ticket'], True])
        self.assertEqual([LAKE, LAKE], [p['region'] for p in f.players])
        self.assertIsNone(self.bar(f, 1))
        f.act(1, 'along', [told['ticket'], True])  # pressed twice
        self.assertEqual([LAKE, LAKE], [p['region'] for p in f.players])

    def test_the_friend_may_ask_to_wait_or_walk_over(self):
        f = self.start(30)
        run(f, 2, axis=(1, 0))
        f.act(1, 'along', [self.bar(f, 1)['ticket'], False])
        self.assertIn('等我一下', f.notices[0][1])
        ticket = f.departing[0]['ticket']
        # Pushing on does not bring the question back at once, and never as a new one (a new one rings).
        for _ in range(8):
            self.assertIsNone(self.bar(f, 1))
            run(f, 1, axis=(1, 0))
        self.assertEqual([RANCH, RANCH], [p['region'] for p in f.players])
        run(f, 6, axis=(1, 0))
        self.assertEqual(ticket, self.bar(f, 1)['ticket'])
        x, y = f.players[0]['pos']
        f.players[1]['pos'] = [x-60, y]
        self.assertTrue(run(f, 4, axis=(1, 0), until=lambda: f.players[0]['region'] == LAKE))
        self.assertEqual(LAKE, f.players[1]['region'])

    def test_who_walks_away_waits_no_longer(self):
        f = self.start(30)
        run(f, 2, axis=(1, 0))
        f.players[0]['pos'][0] -= 300
        run(f, .1)
        self.assertIsNone(self.bar(f, 1))
        self.assertEqual(['先不出发了，想走的时候再来吧。', '甲先不出发了。'], [n[1] for n in f.notices])

    def test_leaving_the_signpost_calls_the_journey_off(self):
        for answer in (False, True):
            f = self.at_sign()
            f.warp(0, MEADOW)
            told = self.bar(f, 1)
            f.players[0]['pos'][1] += SIGN_REACH
            if answer:  # pressed at the very same moment
                f.act(1, 'along', [told['ticket'], True])
            else:
                run(f, .1)
            self.assertEqual([RANCH, RANCH], [p['region'] for p in f.players])
            self.assertIsNone(self.bar(f, 1))
            self.assertEqual(['先不出发了，想走的时候再来吧。', '甲先不出发了。'], [n[1] for n in f.notices])
        # Who was asked to wait and then walks away has nothing to add.
        f = self.at_sign()
        f.warp(0, MEADOW)
        f.act(1, 'along', [self.bar(f, 1)['ticket'], False])
        f.players[0]['pos'][1] += SIGN_REACH
        f.notices = [None, None]
        run(f, .1)
        self.assertEqual([None, None], f.notices)

    def at_sign(self):
        f = self.start(30)
        x, y = sign_center(RANCH)
        f.players[0]['pos'] = [x, y+20]
        f.players[1]['pos'] = [x-700, y]
        for signs in f.signs:
            signs.update((RANCH, MEADOW)) if isinstance(signs, set) else signs.extend((RANCH, MEADOW))
        run(f, .1)
        return f

    def test_a_friend_who_does_not_answer_keeps_nobody_at_the_exit(self):
        f = self.start(30)
        run(f, 1, axis=(1, 0))
        run(f, 13)
        f.cross(0, gate(RANCH, LAKE))
        self.assertEqual([LAKE, LAKE], [p['region'] for p in f.players])
        self.assertIn('带着你来到了', f.notices[1][1])

    def test_a_house_has_the_same_rule(self):
        f = game()
        door = next(g for z in range(OUTDOORS) for g in GATES[z] if g['to'] == Z('room.lighthouse'))
        z = next(z for z in range(OUTDOORS) if door in GATES[z])
        for gap, there in ((14, z), (3, door['to'])):
            put(f, 0, z, door['x'], door['y'])
            put(f, 1, z, door['x']+gap, door['y'])
            f.departing = [None, None]
            f.pressed_at = [f.now, f.now]
            f.cross(0, door)
            self.assertEqual([there, there], [p['region'] for p in f.players])
        back = GATES[there][0]
        f.players[1]['pos'][0] += 300
        f.cross(0, back)
        self.assertEqual([there, there], [p['region'] for p in f.players])
        f.act(1, 'along', [self.bar(f, 1)['ticket'], True])
        self.assertEqual([z, z], [p['region'] for p in f.players])

    def test_a_busy_friend_is_told_once_free(self):
        f = self.start(6)
        f.tide_open(1, 'lake_welcome')
        f.listen[0] = None
        self.assertIs(False, f.cross(0, gate(RANCH, LAKE)))
        self.assertIn('还在忙', f.notices[0][1])
        self.assertIsNone(f.departing_view(1))
        f.panel[1] = None
        self.assertIsNotNone(self.bar(f, 1))

    def test_a_friend_who_fishes_is_named_as_the_reason(self):
        f = self.start(6)
        f.life.lines[1] = dict(phase='wait', at=f.now)
        self.assertIsNone(f.leaving(0, LAKE, ('cross', 0, gate(RANCH, LAKE))))
        self.assertIn('在钓鱼', str(f.notices[0]))

    def test_absent_or_separated_friends_hold_nobody_up(self):
        f = self.start(30)
        f.offline[1] = True
        f.cross(0, gate(RANCH, LAKE))
        self.assertEqual(LAKE, f.players[0]['region'])
        f.offline[1] = False
        f.cross(0, gate(LAKE, RANCH))
        self.assertEqual([RANCH, RANCH], [p['region'] for p in f.players])

    def test_a_friend_who_put_the_controller_down_comes_along(self):
        f = self.start(30)
        f.tide_open(1, 'lake_welcome')
        f.listen[0] = None
        f.now += 61
        f.act(0, 'axis', [1, 0])
        f.act(1, 'axis', [0, 0])  # sent by the page alone
        f.cross(0, gate(RANCH, LAKE))
        self.assertEqual([LAKE, LAKE], [p['region'] for p in f.players])
        self.assertIsNone(f.panel[1])

    def test_a_friend_arrives_further_inside_than_the_exit(self):
        # On the row of the exit a step to the side would lead straight back out.
        for z in range(OUTDOORS):
            for door in GATES[z]:
                if door['to'] >= OUTDOORS or door['kind'] != 'gate' or door['ferry']:
                    continue
                f = game()
                if {z, door['to']} & set(f.roadworks):
                    continue  # a closed road ends at the exit
                way = inward(door['to'], door['landing'])
                if way == (0, 0):
                    continue
                spot = f.companion_landing(center(*door['landing']), door['to'], 1, way)
                x, y = cell(spot)
                ahead = (x-door['landing'][0])*way[0]+(y-door['landing'][1])*way[1]
                self.assertGreater(ahead, 0, (z, door['to']))

    def apart(self):
        """The friend lost the connection, and trainer 0 went on to the lake."""
        f = self.start(30)
        f.set_presence([False, True])
        f.cross(0, gate(RANCH, LAKE))
        self.assertEqual([LAKE, RANCH], [p['region'] for p in f.players])
        return f

    def test_a_friend_who_comes_back_is_brought_to_the_other_map(self):
        f = self.apart()
        run(f, 5)
        self.assertEqual(RANCH, f.players[1]['region'])  # nobody there to bring
        f.set_presence([False, False])
        run(f, .1)
        self.assertEqual([LAKE, LAKE], [p['region'] for p in f.players])
        self.assertLess(dist(f.players[0]['pos'], f.players[1]['pos']), 6*24)
        self.assertIn('你回到了甲身边', f.notices[1][1])
        self.assertIn('乙回来了', f.notices[0][1])
        run(f, 3)
        self.assertEqual([LAKE, LAKE], [p['region'] for p in f.players])

    def test_who_is_busy_is_not_disturbed_by_the_one_who_comes_back(self):
        for busy in (0, 1):
            f = self.apart()
            free = Field.busy
            with mock.patch.object(Field, 'busy', lambda f, i, *a, **k: i == busy or free(f, i, *a, **k)):
                f.set_presence([False, False])
                f = pickle.loads(pickle.dumps(f))
                run(f, 1)
                self.assertEqual([LAKE, RANCH], [p['region'] for p in f.players])
                self.assertIn('等忙完就接你过去', f.notices[1][1])
                f.notices[1] = None
                run(f, 1)
                self.assertIsNone(f.notices[1])  # once
            run(f, .1)
            self.assertEqual([LAKE, LAKE], [p['region'] for p in f.players])

    def test_what_is_told_only_once_is_read_before_going_to_the_friend(self):
        for owed in ((CALL,), (CALL, EVIDENCE)):
            for fighting in (False, True):
                f = self.start(30)
                f.tide_story['active'] = True
                f.panel, f.listen, f.unread = [None, None], [None, None], [[], []]
                for n, key in enumerate(owed):
                    f.owe_talk(1, key, n+1)
                f.set_presence([False, True])
                with mock.patch.object(Field, 'gate_open', lambda *a: True):
                    f.cross(0, gate(RANCH, LAKE))
                f.panel[0] = None
                f.players[0]['battling'] = fighting
                f.set_presence([False, False])
                if fighting:
                    with mock.patch.object(Field, 'mate_fights', lambda f, i: i == 1):
                        run(f, .5)
                    self.assertIsNone(f.panel[1])
                f.players[0]['battling'] = False
                read = []
                for _ in owed:
                    run(f, .2)
                    self.assertEqual([LAKE, RANCH], [p['region'] for p in f.players], (owed, fighting))
                    read.append(f.panel[1] and f.panel[1][0])
                    f.panel[1] = None
                self.assertEqual(list(owed), read)
                run(f, .2)
                self.assertEqual([], f.unread[1])
                self.assertEqual([LAKE, LAKE], [p['region'] for p in f.players], (owed, fighting))

    def owing(self, f, i=1):
        f.tide_story['active'] = True
        f.panel, f.listen, f.unread = [None, None], [None, None], [[], []]
        f.seen[i][CALL] = 1  # the farmer has called already and does not call again
        f.owe_talk(i, CALL, 1)

    @anywhere
    def test_a_rider_who_comes_back_gets_off_to_read(self):
        for away in (True, False):
            for speed in (0, 200):
                f = self.start(30)
                n = give(f, 1, 'rapidash', False)
                f.books[1][n]['walked'] = NEED
                put(f, 1, RANCH, 26, 34)
                f.act(1, 'interact', {'ride': 'on', 'id': 'land'})
                run(f, 1.6)
                self.assertTrue(f.steed_mine(1))
                self.owing(f)
                f.set_presence([False, True])
                if away:
                    with mock.patch.object(Field, 'gate_open', lambda *a: True):
                        f.cross(0, gate(RANCH, LAKE))
                f.panel[0] = None
                f.players[1]['ride']['v'] = speed
                f.set_presence([False, False])
                # The stick is held all the time: nobody has to think of getting off.
                self.assertTrue(run(f, 6, 1, axis=(-1, 0), until=lambda: f.panel[1]), (away, speed))
                self.assertEqual((CALL, RANCH), (f.panel[1][0], f.players[1]['region']))
                self.assertNotIn('ride', f.players[1])
                self.assertTrue(clear(f.players[1]['pos'], RANCH, f.walls(1, RANCH)))
                f.panel[1] = None
                run(f, .3)
                self.assertEqual(LAKE if away else RANCH, f.players[1]['region'])
                self.assertFalse(f.unread[1])

    def test_a_call_from_one_place_stays_there(self):
        f = self.start(30)
        f.flags.update({'lake_first': '1', 'lake_net': '1', LAPRAS: '1'})
        self.owing(f)
        f.at_sea[1] = RANCH
        f.players[1]['region'] = LAKE
        f.keep_afloat(1)
        self.assertEqual([[CALL, RANCH, 1]], f.unread[1])

    @anywhere
    def test_what_is_unread_on_the_water_goes_along_to_the_shore(self):
        for friend_afloat in (False, True):
            f = self.start(30)
            f.flags.update({'lake_first': '1', 'lake_net': '1', LAPRAS: '1'})
            for i in (0, 1):
                give(f, i, 'lapras')
            afloat(f, BAY, 30, 30, 1)
            put(f, 0, LAKE, 33, 29)
            if friend_afloat:
                f.act(0, 'interact', {'ride': 'on'})
                run(f, 1.3)
                self.assertTrue(f.afloat(0))
            self.owing(f)
            f.set_presence([False, True])
            f.set_presence([False, False])
            f = pickle.loads(pickle.dumps(f))
            with mock.patch.object(Field, 'bay_held', lambda *a: False):
                run(f, .1)
            self.assertEqual([LAKE, LAKE], [p['region'] for p in f.players])
            if friend_afloat:
                run(f, 2)
                self.assertTrue(f.afloat(1))
                self.assertIsNone(f.panel[1])
                self.assertEqual([[CALL, LAKE, 1]], f.unread[1])
                f.act(0, 'interact', {'ride': 'off'})
                run(f, 1.5)
            self.assertEqual(CALL, f.panel[1] and f.panel[1][0], friend_afloat)

    def test_the_one_who_is_there_leaves_as_well_and_the_last_to_come_back_is_brought(self):
        f = self.apart()
        f.set_presence([True, True])
        f.set_presence([True, False])
        run(f, 1)
        self.assertEqual([LAKE, RANCH], [p['region'] for p in f.players])
        f.set_presence([False, False])
        run(f, .1)
        self.assertEqual([RANCH, RANCH], [p['region'] for p in f.players])

    def test_fast_travel_takes_both_once_the_friend_agrees(self):
        f = self.at_sign()
        f.warp(0, MEADOW)
        self.assertEqual([RANCH, RANCH], [p['region'] for p in f.players])
        f.act(1, 'along', [self.bar(f, 1)['ticket'], True])
        self.assertEqual([MEADOW, MEADOW], [p['region'] for p in f.players])


class Talks(unittest.TestCase):
    def setUp(self):
        self.f = f = game()
        f.tide_story['active'] = True
        f.flags.update({'road': '1'})
        s = SPOTS[FRAUD]
        put(f, 0, RANCH, s['x'], s['y']+1)
        put(f, 1, RANCH, s['x']-12, s['y']+3)
        for row in f.seen:
            row['ranch_call'] = 1

    def open(self):
        self.f.inspect(0, FRAUD)
        self.f.tick(.05)

    def test_the_friend_hears_it_and_either_may_answer(self):
        f = self.f
        self.open()
        mine, other = f.point_of(0), f.point_of(1)
        self.assertEqual(mine['dialogue'], other['dialogue'])
        self.assertTrue(other['mirror'])
        self.assertEqual([30, 30], f.life.coins)
        hold(f, 'pay')
        self.assertEqual('both', f.flags[CHOICE])  # each pays half
        self.assertEqual([0, 0], f.life.coins)
        f.tick(.05)
        self.assertTrue(all(f.panel))

    def test_the_winner_of_a_quarrel_chooses_from_where_they_stand(self):
        f = self.f
        self.open()
        hold(f, 'pay', 'refuse')
        hold(f, 'pay', 'refuse')
        self.assertEqual('settle', f.panel[0][0])
        f.act(0, 'resolve', [f.panel[0][1], 'yield'])
        hold(f, 'refuse', 'pay')  # only the friend's choice counts now
        self.assertIn(CHOICE, f.flags)
        self.assertEqual([0, 0], f.life.coins)
        self.assertIsNone(f.decider)

    def test_the_right_to_decide_ends_with_the_question(self):
        f = self.f
        self.open()
        hold(f, 'pay', 'refuse')
        hold(f, 'pay', 'refuse')
        f.act(0, 'resolve', [f.panel[0][1], 'yield'])
        f.tick(.05)
        self.assertIsNotNone(f.decider)
        for i in (0, 1):
            f.act(i, 'dismiss', None)
        f.tick(.05)
        self.assertIsNone(f.decider)

    def test_a_dismissed_night_does_not_come_back_in_the_next_quarrel(self):
        f = self.f
        self.assertTrue(f.ask_rest(0, 8))
        f.act(0, 'dismiss', None)
        f.act(1, 'dismiss', None)
        f.tick(.05)
        self.assertIsNone(f.resting)
        self.open()
        hold(f, 'pay', 'refuse')
        hold(f, 'pay', 'refuse')
        f.act(1, 'resolve', [f.panel[1][1], 'yield'])
        self.assertEqual(FRAUD, f.panel[0][0])

    def test_news_of_the_companion_reaches_the_player(self):
        f = Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], True, seed=5)
        f.tell(1, (('B', '给你。'),))
        for seat in range(2):
            f.big(seat, '发现了小路！')
        self.assertEqual([2, 0], [len(w) for w in f.words])
        self.assertIsNone(f.panel[1])

    def test_money_is_told_in_words(self):
        f = self.f
        self.open()
        hold(f, 'pay')
        for _ in range(3):
            f.tick(.05)
        texts = ''
        for _ in range(4):
            point = f.point_of(0)
            if not point:
                break
            texts += point['text']
            f.act(0, 'dismiss', None)
            f.tick(.05)
        self.assertIn('30 金币', texts)
        self.assertIn('还剩 0 金币', texts)

    def test_a_friend_in_a_battle_is_left_alone(self):
        f = self.f
        f.flags.update({'lake_first': '1'})
        f.begin_trial(1, NET, False)
        self.open()
        self.assertIsNone(f.panel[1])

    def test_the_listener_may_finish_reading(self):
        f = self.f
        self.open()
        f.point_of(1)
        both = [f.trip_view(i)['point'].get('along') for i in (0, 1)]
        f.act(0, 'dismiss', None)
        f.tick(.05)
        self.assertIsNone(f.panel[0])
        self.assertEqual([[True, True], False], [both, 'along' in f.trip_view(1)['point']])
        left = f.point_of(1)
        self.assertTrue(left['dialogue'])
        self.assertEqual([], left['buttons'])
        f.act(1, 'dismiss', None)
        self.assertIsNone(f.panel[1])

    def test_a_word_for_the_speaker_alone_is_not_shown_to_the_listener(self):
        for both in (False, True):
            f = self.setUp() or self.f
            self.open()
            page = f.point_of(1)['text']
            f.tell(0, (('旁白', '好友用了你背包里的面包。'),), both=both)
            f.act(0, 'dismiss', None)
            for _ in range(3):
                f.tick(.05)
            self.assertEqual('word', f.panel[0][0])
            left = f.point_of(1)
            self.assertEqual((page, []), (left['text'], left['buttons']))
            f.act(1, 'dismiss', None)
            f.tick(.05)
            # What concerns both comes once the listener has finished.
            self.assertEqual(both, bool(f.panel[1]))
            if both:
                self.assertEqual('word', f.panel[1][0])
                f.act(1, 'dismiss', None)
                f.tick(.05)
                self.assertIsNone(f.panel[1])
            self.assertEqual('word', f.panel[0][0])

    def test_two_stories_told_at_the_same_time_are_not_one_talk(self):
        f = self.f
        f.panel, f.words = [None, None], [[], []]
        for theirs, along in ((('旁白', '风停了。'), True), (('小豆', '风停了。'), False), (('旁白', '下雨了。'), False)):
            f.words = [[], []]
            f.tell(0, (('旁白', '风停了。'),), '旁白', both=False)
            f.tell(1, (theirs,), theirs[0], both=False)
            f.panel = [('word', 1), ('word', 2)]
            self.assertEqual([along]*2, [f.reads_along(i) for i in (0, 1)])
        f.panel = [('help_friend', 3), ('help_friend', 4)]  # each of them thinks for themselves
        self.assertFalse(f.reads_along(0))

    def test_the_same_words_do_not_stop_the_friend_twice(self):
        f = self.f
        f.flags[CHOICE] = 'refused'  # a question for both comes up every time
        self.open()
        f.act(1, 'dismiss', None)
        f.act(0, 'dismiss', None)
        f.tick(.05)
        self.open()
        self.assertTrue(f.panel[0])
        self.assertIsNone(f.panel[1])

    def test_a_late_dismiss_does_not_close_the_next_page(self):
        f = self.f
        self.open()
        old = f.panel[0][1]
        f.ticket += 1
        f.panel[0] = (f.panel[0][0], f.ticket)
        f.act(0, 'dismiss', old)
        self.assertTrue(f.panel[0])
        f.act(0, 'dismiss', f.panel[0][1])
        self.assertFalse(f.panel[0])

    def test_a_friend_who_left_the_controller_does_not_block_a_decision(self):
        f = self.f
        self.open()
        ticket, (pay, cmd) = f.point_of(0)['ticket'], f.joint(0)
        def held(seconds, answer=cmd):
            f.act(0, 'pledge', [ticket, None])
            for _ in range(int(seconds/.2)):
                f.act(0, 'pledge', [ticket, answer])
                run(f, .2)
        f.pressed_at[1] = f.now
        held(3)
        self.assertNotIn(CHOICE, f.flags)
        f.pressed_at[1] = f.now-AWAY
        held(3, pay)  # not with the coins of somebody who is away
        self.assertNotIn(CHOICE, f.flags)
        held(3)
        self.assertIn(CHOICE, f.flags)

    def test_a_forged_answer_does_nothing(self):
        f = self.f
        self.open()
        f.act(1, 'resolve', [f.point_of(1)['ticket']+5, 'pay'])
        f.act(1, 'resolve', [f.point_of(1)['ticket'], 'fight'])
        self.assertNotIn(CHOICE, f.flags)


if __name__ == '__main__':
    unittest.main()
