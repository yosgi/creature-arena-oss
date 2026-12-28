"""Apart in the misty woods: whoever waits has something to do, nobody waits for ever, and what follows
the ending."""
import unittest

from stories import fog, fog_data
from stories.fog import ENTER, GRANNY, HEARD, LEAD, STRAIGHT, STRAYS, TAG, THIN, TUFTS, WOODS
from stories.lake import LAKE
from world.regions import center

from test_fog_story import Helpers


class Waiting(Helpers):
    def met(self, i, key):
        self.look(i, key)
        self.shut(i)

    def test_every_order_of_the_two_talks_gives_the_waiting_one_a_task(self):
        for key, tasks in ((LEAD, STRAYS), (GRANNY, TUFTS)):
            for i in (0, 1):
                with self.subTest(key=key, seat=i):
                    self.setUp()
                    f = self.f
                    self.enter()
                    self.assertIsNone(f.nearest(i, tasks[0]))
                    self.met(i, key)
                    self.assertIn(f.goal(i)['id'], tasks)
                    self.assertIsNone(f.nearest(1-i, tasks[0]))  # nothing of it for the friend
                    for n, spot in enumerate(tasks):
                        self.look(i, spot)
                        self.assertIsNone(f.panel[i])
                        self.assertEqual((fog_data.SENT_HOME if tasks is STRAYS else fog_data.GATHERED)[n], f.notices[i][1])
                        self.assertIsNone(f.nearest(i, spot))
                    self.assertEqual(fog_data.BELL, f.goal(i)['id'])
                    self.met(1-i, GRANNY if key == LEAD else LEAD)
                    self.assertIn(THIN, f.flags)
                    self.assertTrue(all(f.nearest(i, k) is None for k in (*STRAYS, *TUFTS)))

    def test_a_bell_is_heard_through_the_mist(self):
        f = self.f
        self.enter()
        self.put(1, (30, 23))
        self.put(0, (15, 23))
        f.act(0, 'interact', dict(play='fw_bell0'))
        self.tick()
        self.assertIn('从西边传来', str(f.notices[1][1]))
        heard = f.notices[1][0]
        self.tick(2)
        self.assertEqual(heard, f.notices[1][0])  # said once
        # Together again nobody needs to be called.
        self.part()
        f.notices[1] = None
        f.act(0, 'interact', dict(play='fw_bell0'))
        self.tick()
        self.assertNotIn('雾里有铃声', str(f.notices[1]))

    def test_a_slow_or_idle_friend_keeps_nobody_waiting(self):
        for how, seconds in (('slow', fog_data.PATIENCE), ('idle', 1)):
            with self.subTest(how):
                self.setUp()
                f = self.f
                self.enter()
                self.met(0, LEAD)
                f.pressed_at[1] = f.now if how == 'slow' else f.now-61
                if how == 'slow':
                    self.assertIsNone(self.look(0, GRANNY))
                for _ in range(seconds):
                    if how == 'slow':
                        f.pressed_at[1] = f.now
                    self.tick(1)
                self.tick(1)
                self.assertEqual(GRANNY, f.goal(0)['id'])
                self.assertIsNotNone(f.nearest(1, GRANNY))  # still open to the friend: the first to come has it
                self.met(0, GRANNY)
                self.assertIn(THIN, f.flags)
                self.assertFalse(self.hidden(0) or self.hidden(1))

    def test_first_come_has_the_talk(self):
        f = self.f
        self.enter()
        self.met(0, LEAD)
        self.tick(fog_data.PATIENCE+1)
        self.look(1, GRANNY)
        self.assertIsNone(self.look(0, GRANNY))
        self.shut(1)
        self.assertEqual((0, 1), f.fog_cast())

    def test_one_with_both_talks_plays_to_the_end(self):
        f = self.f
        self.put(1, (20, 20), LAKE)
        self.enter((0,))
        self.met(0, LEAD)
        self.tick(14)
        self.met(0, GRANNY)
        self.tick()
        self.shut(0)
        self.assertIn(THIN, f.flags)
        a = self.look(0, fog.BRIDGE)
        self.assertNotIn('more', dict(a['buttons']))
        self.assertNotIn('小岚', a['text'])
        self.pick(0, STRAIGHT)
        self.assertEqual(STRAIGHT, f.flags[fog.ROUTE])

    def test_alone_nobody_answers_for_the_friend(self):
        f = self.f
        self.put(1, (20, 20), LAKE)
        self.put(0, (4, 24))
        self.tick()
        self.assertEqual(ENTER, self.panel(0))
        self.assertNotIn('你的声音', f.actions(0)['text'])
        self.assertNotIn('小岚', f.actions(0)['text'])

    def test_a_restart_while_waiting_keeps_the_tasks_and_the_way_out(self):
        def halfway():
            self.enter()
            self.met(0, LEAD)
            self.look(0, STRAYS[1])
        f = self.reload(halfway)
        for i in (0, 1):
            self.shut(i)
        self.assertEqual('1', f.flags[fog_data.HOME])
        self.assertIsNone(f.nearest(0, STRAYS[1]))
        self.assertEqual('0', f.flags[HEARD[LEAD]])
        for _ in range(fog_data.PATIENCE+2):
            self.tick(1)
        self.met(0, GRANNY)
        self.assertIn(THIN, f.flags)


class Tag(Helpers):
    def finished(self, end='detour'):
        f = self.f
        f.flags.update({fog.START: '1', HEARD[LEAD]: '0', HEARD[GRANNY]: '1', THIN: '1', fog.ROUTE: end, fog.END: end, fog.FOX: '0'})
        self.put(0, (20, 24))
        self.put(1, (21, 24))
        self.tick()
        for i in (0, 1):
            self.shut(i)

    def test_the_tag_is_noticed_once_by_each_and_named_as_a_goal(self):
        f = self.f
        self.finished()
        self.assertEqual(TAG, f.goal(0)['id'])
        self.at(0, TAG)
        self.put(1, (46, 42))
        self.tick()
        self.assertEqual([TAG, TAG], [self.panel(0), self.panel(1)])
        self.assertEqual(f.actions(0)['dialogue'], f.actions(1)['dialogue'])  # one talk, listened to by both
        self.assertEqual(1, len({f.panel[i][1] for i in (0, 1)}))
        text = f.actions(0)['text']
        self.assertIn('又是那伙人', text)
        self.assertIn('小岚：', text)
        for i in (0, 1):
            f.act(i, 'heard', f.panel[i][1])
        for i in (0, 1):
            self.shut(i)
        self.tick(3)
        self.assertEqual([None, None], f.panel)
        self.assertIsNone(f.fog_target(0))
        self.assertIn('新挖的', self.look(0, TAG)['text'])

    def test_a_friend_without_a_connection_for_a_moment_still_shares_the_talk(self):
        f = self.f
        self.finished()
        self.at(0, TAG)
        self.put(1, (46, 42))
        f.offline[1] = True
        self.tick(1)
        self.assertEqual([None, None], f.panel)
        f.offline[1] = False
        self.tick(.3)
        self.assertEqual(TAG, self.panel(0))
        self.assertEqual(f.panel[0], f.panel[1])
        self.assertIn('小岚：', f.actions(0)['text'])

    def test_whoever_comes_alone_speaks_alone(self):
        f = self.f
        self.finished()
        self.at(0, TAG)
        self.tick()
        self.assertEqual(TAG, self.panel(0))
        self.assertNotIn('小岚：', f.actions(0)['text'])
        self.assertIsNone(f.panel[1])

    def test_it_holds_up_nothing(self):
        self.finished()
        self.assertTrue(self.f.fog_done())
        self.put(0, (20, 20), LAKE)
        self.assertNotEqual(TAG, (self.f.goal(0) or {}).get('id'))


if __name__ == '__main__':
    unittest.main()
