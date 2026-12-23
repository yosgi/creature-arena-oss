import unittest

from world.regions import TOWN
from rooms.session import Adventure


class AdventureOpening(unittest.TestCase):
    def test_two_players_confirm_starters_privately_and_enter_the_field(self):
        game = Adventure()

        def send(seat, action, value=None):
            game.act(seat, dict(rev=game.revision, action=action, value=value))

        for i in range(2):
            send(i, 'ok', dict(name='旅行者', look=i))
        self.assertEqual(game.kind, 'pick')

        send(0, 'ok', [2])
        self.assertEqual(game.view(0)['scene']['pending'], [2])
        self.assertIsNone(game.view(1)['scene']['pending'])
        self.assertEqual(game.players[0]['owned'], [])
        send(0, 'cancel')
        self.assertFalse(game.ready[0])
        send(0, 'ok', [4])
        send(1, 'ok', [4])

        for i in range(2):
            view = game.view(i)
            self.assertEqual(view['scene']['kind'], 'field')
            self.assertEqual(view['players'][i]['region'], TOWN)
            self.assertEqual(view['players'][i]['team'], [4])
            self.assertEqual(view['scene']['book'][0]['level'], 1)
