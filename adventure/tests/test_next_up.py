"""Whom a trainer frames to come in next: what the server believes of it, and that the battle engine hears it."""
import unittest

from battle.bridge import Match
from field.wild import Field
from real_battle import started
from stories import registry  # noqa: F401  (registers the places of the stories)
from world.regions import HOME


class Words(unittest.TestCase):
    def setUp(self):
        self.game = Match([], True, opponents=[], gates=[])

    def tell(self, n, unit='player_1', seat=0, fight=None):
        self.game.action(seat, 'next', dict(fight=self.game.id if fight is None else fight, unit=unit, n=n))
        return {seat: (row['unit'], row['n']) for seat, row in self.game.next_up.items()}

    def test_the_last_word_counts_and_goes_out_once(self):
        self.tell(1)
        self.assertEqual({0: ('player_2', 2)}, self.tell(2, 'player_2'))

    def test_a_word_that_comes_twice_or_late_is_not_heard(self):
        self.tell(3, 'player_2')
        self.assertEqual({0: ('player_2', 3)}, self.tell(2))
        self.game.next_up = {}  # it went to the engine
        self.assertEqual({}, self.tell(3, 'player_2'))

    def test_each_seat_has_its_own(self):
        self.tell(5, 'player_1')
        self.assertEqual({0: ('player_1', 5), 1: ('a2_1', 1)}, self.tell(1, 'a2_1', seat=1))

    def test_a_word_for_another_battle_or_nonsense_is_not_heard(self):
        self.assertEqual({}, self.tell(1, fight='the last one'))
        for n in (0, -1, 1.5, True, None, '2', 1 << 40):
            self.assertEqual({}, self.tell(n), n)
        for unit in (None, 7, 'x'*50, '小火龙', {}):
            self.assertEqual({}, self.tell(1, unit), unit)
        for value in (None, [], 'player_1', 3):
            self.game.action(0, 'next', value)
        self.assertEqual({}, self.game.next_up)

    def test_after_the_end_nobody_listens(self):
        self.game.winner = 'A'
        self.assertEqual({}, self.tell(1))


class Engine(unittest.IsolatedAsyncioTestCase):
    async def test_the_engine_remembers_it_and_tells_a_page_that_comes_back(self):
        field = Field([dict(partner=0), dict(partner=1)], False, seed=7)
        for player in field.players:
            player['pos'] = HOME.copy()
        field.start(0, field.spawn(field.players[0]['region'], HOME.copy(), 'squirtle'))
        battle = field.fights[0]
        game = battle.game
        field.act(0, 'load', None)
        await started(self, field, 0, game)
        field.act(0, 'mount', game.id)
        game.meta['count'] = 0

        async def known():
            await field.advance(0)
            await field.advance(0)
            self.assertEqual(('', ''), (game.winner, game.failure))
            return game.frames[0]['controls']['next']

        roster = [mon['id'] for mon in game.frames[0]['controls']['roster']]
        self.assertEqual(dict(unit='', n=0), await known())
        field.act(0, 'next', dict(fight=game.id, unit=roster[-1], n=1))
        self.assertEqual(dict(unit=roster[-1], n=1), await known())
        # Not of this team: the engine keeps what it knew.
        field.act(0, 'next', dict(fight=game.id, unit='opponent_0', n=2))
        self.assertEqual(dict(unit=roster[-1], n=1), await known())
        field.act(0, 'next', dict(fight=game.id, unit=roster[0], n=3))
        self.assertEqual(dict(unit=roster[0], n=3), await known())


if __name__ == '__main__':
    unittest.main()
