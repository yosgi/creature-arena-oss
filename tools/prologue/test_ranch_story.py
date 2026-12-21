import tempfile
import unittest
from pathlib import Path

import saves
from journey import SPOTS
from ranch_story import CHOICE, EVIDENCE, FRAUD, HUT, RANCH, RETURN, SHEEP, SHEEP_HOME
from regions import MAPS, center
from rooms import Room


class RanchStoryTest(unittest.TestCase):
    def setUp(self):
        folder = self.enterContext(tempfile.TemporaryDirectory())
        self.room = Room()
        self.room.path = Path(folder) / 'ABCDEFGH.gz'
        self.room.tokens = ['payer', 'partner']

    def start(self, solo=False):
        game = self.room.game
        game.solo = solo
        game.players[0]['name'] = '甲'
        game.players[1]['name'] = '乙'
        game.open_picker()
        game.choose(0, [0])
        if not solo:
            game.choose(1, [1])
        self.field = game.field
        for seat in ([0] if solo else [0, 1]):
            self.choose(seat, 'continue')
        return self.field

    def talk(self, seat):
        point = SPOTS[FRAUD]
        self.field.players[seat].update(region=RANCH, pos=center(point['x'], point['y']))
        self.field.act(seat, 'site', FRAUD)
        return self.field.actions(seat)

    def choose(self, seat, command, point=None):
        panel = point or self.field.actions(seat)
        self.field.act(seat, 'resolve', [panel['ticket'], command])

    def inspect_bell(self, seat):
        field = self.field
        x, y = MAPS[HUT]['inspect']
        field.players[seat].update(region=HUT, pos=center(x, y+2))
        field.act(seat, 'interact', 'inspect')
        for _ in range(30):
            field.tick(.05)
            if field.panel[seat]:
                break
        self.assertEqual(field.actions(seat)['id'], EVIDENCE)
        field.act(seat, 'dismiss', None)

    def restore(self):
        saves.checkpoint(self.room)
        new_room = Room()
        new_room.path = self.room.path
        self.assertTrue(saves.restore(new_room, 'partner'))
        self.room = new_room
        self.field = new_room.game.field
        return self.field

    def test_other_seat_can_investigate_and_win_refund_only_goes_to_payer(self):
        field = self.start()
        field.life.coins[:] = [80, 100]
        payer = self.talk(0)
        stale = self.talk(1)
        self.choose(0, 'pay', payer)
        self.choose(1, 'pay', stale)
        self.assertEqual(field.life.coins, [0, 100])
        field = self.restore()
        self.assertEqual(field.life.coins, [0, 100])

        self.inspect_bell(1)
        self.assertEqual(field.goal(0)['id'], FRAUD)
        self.talk(1)
        self.choose(1, 'fight')
        field.finish_trial(field.fights[1], 'B')
        self.assertEqual(field.life.coins, [0, 100])
        self.assertNotIn(FRAUD, field.flags)
        field.act(1, 'ok', None)
        self.talk(1)
        self.choose(1, 'fight')
        field.finish_trial(field.fights[1], 'A')
        self.assertEqual(field.life.coins, [80, 100])
        self.assertEqual(field.results[1]['coins'], 0)
        field.act(1, 'ok', None)
        self.assertEqual(field.actions(1)['id'], RETURN)
        field = self.restore()
        self.assertEqual(field.life.coins, [80, 100])
        for seat in (0, 1):
            self.assertIsNone(field.nearest(seat, FRAUD))
            self.assertEqual(tuple(field.nearest(seat, SHEEP)[k] for k in ('x', 'y')), SHEEP_HOME)

    def test_refuse_allows_solo_to_finish_without_changing_wallet(self):
        field = self.start(solo=True)
        field.life.coins[0] = 79
        point = self.talk(0)
        self.assertNotIn('pay', dict(point['buttons']))
        self.choose(0, 'pay', point)
        self.assertNotIn(CHOICE, field.flags)
        self.choose(0, 'refuse', point)
        self.assertEqual(field.goal(0)['id'], EVIDENCE)
        self.inspect_bell(0)
        self.talk(0)
        self.choose(0, 'fight')
        self.assertEqual(field.fights[0].seats, [0])
        field.finish_trial(field.fights[0], 'A')
        self.assertEqual(field.life.coins, [79, 30])


if __name__ == '__main__':
    unittest.main()
