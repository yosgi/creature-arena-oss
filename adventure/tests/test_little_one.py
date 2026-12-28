"""A partner with the mark `stays` keeps its form until its trainer says yes (stories/little_one.py)."""
import unittest

from battle import comeback
from battle.encounter import member, reward
from creatures.field_data import LINES
from stories.little_one import ASKS, MARK
from test_lake_walks import field
from world.regions import Z, center

STEP = .075
FOE = dict(key='gastly', level=9, rank=1)


class LittleOne(unittest.TestCase):
    def setUp(self):
        self.f = f = field((20, 38))
        f.sky = '晴'
        for i in (0, 1):
            f.join_team(i, 'bay_carp')
        f.now += 20
        f.tick_cards()
        self.n = [next(n for n, m in enumerate(book) if m.get('bond') == 'bay_carp') for book in f.books]
        self.run_for(.2)

    def small(self, i=0):
        return self.f.books[i][self.n[i]]

    def lead(self, i=0):
        self.f.manage(i, ['lead', self.n[i]])

    def run_for(self, seconds):
        end = self.f.now+seconds
        while self.f.now < end:
            self.f.tick(STEP)

    def wins(self, i=0, times=1):
        for _ in range(times):
            self.f.grow(i, self.n[i], FOE)

    def asked(self, i=0):
        end = self.f.now+12
        while self.f.now < end:
            self.f.tick(STEP)
            if self.f.panel[i] and self.f.panel[i][0] == ASKS and self.f.listen[i] is None:
                return self.f.actions(i)
        return None

    def test_the_heat_of_battle_does_not_decide_for_it(self):
        f = self.f
        self.assertIsNotNone(self.small().get(MARK))
        self.assertIsNone(comeback.target(f, 0, self.n[0], FOE))
        before = self.small()['xp']
        self.wins(times=4)
        self.assertEqual('magikarp', self.small()['form'])
        self.assertGreater(self.small()['xp'], before)

    def test_the_mark_is_on_the_creature_not_on_its_species(self):
        other = member('magikarp', self.small()['level'], 0)
        self.assertNotEqual('magikarp', reward(other, FOE, LINES['magikarp'], 10)['form'])

    def test_it_asks_at_a_quiet_moment_and_waits_for_the_next_level(self):
        f = self.f
        self.lead()
        self.assertIsNone(self.asked(), 'it has only just come along')
        self.wins(times=3)
        level = self.small()['level']
        self.assertGreater(level, self.small()[MARK][0])
        f.results[0] = dict(id='r', outcome='A')
        self.assertIsNone(self.asked(), 'while a result is on the screen')
        f.results[0] = None
        page = self.asked()
        self.assertEqual(['grow', 'stay'], [cmd for cmd, _ in page['buttons']])
        f.act(0, 'resolve', [page['ticket'], 'stay'])
        self.assertEqual('magikarp', self.small()['form'])
        self.run_for(.3)
        self.assertIn('再来问你', f.actions(0)['text'], 'no answer')
        self.assertIsNone(f.panel[1], 'it is between the two of them')
        f.act(0, 'dismiss', f.panel[0][1])
        self.assertIsNone(self.asked(), 'asked again at once')
        self.assertIn('magikarp', f.players[0]['lead'])

    def test_closing_the_question_puts_it_off(self):
        f = self.f
        self.lead()
        self.wins(times=3)
        f.act(0, 'dismiss', self.asked()['ticket'])
        self.run_for(.3)
        self.assertIn('再来问你', f.actions(0)['text'])
        f.act(0, 'dismiss', f.panel[0][1])
        self.assertIsNone(self.asked(), 'asked again at once')
        self.assertEqual('magikarp', self.small()['form'])

    def test_yes_lets_it_grow_once_and_for_good(self):
        f = self.f
        self.lead()
        self.wins(times=3)
        page = self.asked()
        f.act(0, 'resolve', [page['ticket'], 'grow'])
        self.assertEqual('gyarados', self.small()['form'])
        self.assertEqual('gyarados', f.players[0]['lead'])
        self.assertNotIn(MARK, self.small())
        grown = f.trip_view(0)['grown']
        self.assertEqual([('magikarp', 'gyarados', True)], [(r['old'], r['form'], r['evolved']) for r in grown['growth']])
        self.assertIsNone(f.trip_view(1)['grown'])
        self.assertEqual('magikarp', self.small(1)['form'], 'the one of the friend is another one')
        self.run_for(31)
        self.assertIsNone(f.trip_view(0)['grown'])
        self.assertNotIn(MARK, self.small())

    def test_a_friend_is_not_asked_and_does_not_decide(self):
        f = self.f
        self.lead()
        self.wins(times=3)
        page = self.asked()
        self.run_for(1)
        self.assertIsNone(f.panel[1])
        f.act(1, 'resolve', [page['ticket'], 'grow'])
        f.join_in(1, 0)
        f.act(1, 'resolve', [page['ticket'], 'grow'])
        self.assertEqual('magikarp', self.small()['form'])

    def test_at_the_highest_level_it_asks_on_another_day(self):
        f = self.f
        self.lead()
        self.wins(times=40)
        self.assertIsNone(self.small()['next'])
        page = self.asked()
        f.act(0, 'resolve', [page['ticket'], 'stay'])
        self.run_for(.3)
        self.assertIn('过一天', f.actions(0)['text'])
        f.act(0, 'dismiss', f.panel[0][1])
        self.assertIsNone(self.asked())
        self.small()[MARK][1] -= 1
        self.assertIsNotNone(self.asked())

    def test_it_asks_from_its_ball_and_on_every_road(self):
        """Whoever never walked with it in front was never asked."""
        f = self.f
        self.assertNotEqual(self.n[0], f.players[0]['slot'])
        self.assertIn(self.n[0], f.party[0])
        for p in f.players:
            p.update(region=Z('windmill_meadow'), pos=center(20, 30))
        self.wins(times=3)
        page = self.asked()
        self.assertIn('精灵球晃个不停', page['text'])
        front = f.players[0]['slot']
        f.act(0, 'resolve', [page['ticket'], 'stay'])
        self.run_for(.3)
        self.assertIn('精灵球安静下来', f.actions(0)['text'])
        f.act(0, 'dismiss', f.panel[0][1])
        self.wins()
        while not self.little_due():
            self.wins()
        page = self.asked()
        f.act(0, 'resolve', [page['ticket'], 'grow'])
        self.assertEqual('gyarados', self.small()['form'])
        self.assertEqual(front, f.players[0]['slot'])

    def little_due(self):
        return self.f.little_due(self.small())

    def test_a_room_from_before_gets_the_mark(self):
        self.small().pop(MARK)
        self.run_for(.2)
        self.assertIn(MARK, self.small())


if __name__ == '__main__':
    unittest.main()
