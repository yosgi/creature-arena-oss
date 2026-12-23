"""Run with python3 -m unittest -v test_solo.py."""
import unittest
from types import SimpleNamespace

from rooms.room import Room


class SingleTrainer(unittest.TestCase):
    def setUp(self):
        self.room = Room()
        self.room.tokens[0] = 'owner'
        self.room.clients[0] = SimpleNamespace(closed=False)
        self.g = self.room.game
        self.profile = dict(name='小岚', look=5)

    def send(self, action, value=None, seat=0):
        self.room.act(seat, dict(action=action, value=value, rev=self.g.revision))

    def test_occupied_seat_is_never_replaced(self):
        self.send('solo', self.profile, seat=1)
        self.assertFalse(self.g.solo)
        self.room.tokens[1] = 'friend'
        self.assertFalse(self.room.can_start_solo())
        self.send('solo', self.profile)
        self.assertFalse(self.g.solo)
        self.assertEqual(self.g.kind, 'lobby')
        self.send('ok', self.profile)
        self.send('ok', dict(name='小林', look=4), seat=1)
        self.assertEqual(self.g.kind, 'pick')
        self.assertFalse(self.g.solo)

    def test_solo_after_ready_preserves_character(self):
        self.send('ok', self.profile)
        self.send('solo')
        self.assertTrue(self.g.solo)
        self.assertEqual(self.g.players[0]['name'], '小岚')
        self.assertEqual(self.g.players[0]['look'], 5)
        self.assertNotEqual(self.g.players[1]['name'], '小岚')
        self.assertFalse(self.room.can_start_solo())

    def test_solo_starter_enters_tide_town(self):
        from world.regions import TOWN

        self.send('solo', self.profile)
        self.send('ok', [0])
        self.assertEqual(self.g.kind, 'field')
        self.assertEqual(self.g.players[0]['region'], TOWN)
        self.assertEqual(self.g.players[0]['team'], [0])
        self.assertEqual(self.g.players[1]['team'], [1])
        self.assertEqual(self.g.view(0)['scene']['book'][0]['level'], 1)
