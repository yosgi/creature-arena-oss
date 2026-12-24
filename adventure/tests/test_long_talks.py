"""Long talks (told_long and heard_out in field/dialogue.py): each trainer is told all of it until the
last page was on their screen; two who read along have both heard it.
"""
import unittest

from rooms.session import Adventure

NAME = 'some_story'


class LongTalks(unittest.TestCase):
    def setUp(self):
        game = Adventure()
        game.open_picker()
        for i in (0, 1):
            game.choose(i, [i])
        self.f = game.field
        self.f.panel[1] = None
        self.f.panel[0] = ('some_place', 7)

    def told(self, i, ticket=7):
        return self.f.told_long(i, NAME, ticket)

    def test_only_the_last_page_counts_and_only_for_its_reader(self):
        f = self.f
        self.assertTrue(self.told(0))
        for wrong in (None, [], 'x', True, 6, 10**9):
            f.act(0, 'heard', wrong)
        f.act(1, 'heard', 7)  # has nothing open
        self.assertTrue(self.told(0, 8) and self.told(1, 9))
        f.act(0, 'heard', 7)
        self.assertTrue(self.told(0))  # the open page keeps its words
        self.assertFalse(self.told(0, 10))
        self.assertTrue(self.told(1, 11))

    def test_two_who_read_along_have_both_heard_it(self):
        for reader in (0, 1):
            self.setUp()
            f = self.f
            f.listen[1], f.mirror[1], f.panel[1] = 0, f.panel[0], f.panel[0]
            self.told(0)
            f.act(reader, 'heard', 7)
            self.assertFalse(self.told(0, 8) or self.told(1, 9))

    def test_who_reads_the_end_alone_hears_it_alone(self):
        f = self.f
        f.listen[1], f.mirror[1], f.panel[1] = 0, f.panel[0], f.panel[0]
        self.told(0)
        f.panel[0], f.leftover[1] = None, dict(ticket=7)
        f.act(1, 'heard', 7)
        f.listen[1] = None
        self.assertTrue(self.told(0, 8))
        self.assertFalse(self.told(1, 9))

    def test_a_friend_who_has_not_heard_it_gets_all_of_it(self):
        f = self.f
        f.seen[0]['told:'+NAME] = '1'
        self.assertFalse(self.told(0))
        f.listen[1] = 0
        self.assertTrue(self.told(0))

    def test_the_report_is_no_sign_of_a_hand_on_the_controller(self):
        f = self.f
        f.now, before = f.now+50, f.pressed_at[0]
        f.act(0, 'heard', 7)
        self.assertEqual(before, f.pressed_at[0])


if __name__ == '__main__':
    unittest.main()
