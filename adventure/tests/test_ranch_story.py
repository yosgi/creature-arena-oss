import tempfile
import unittest
from pathlib import Path

from rooms import saves
from field.journey import SPOTS
from stories.ranch import (CALL, CHOICE, EVIDENCE, FRAUD, HERDER, HERDER_BESIDE, HERDER_LOOK, HERDER_OUTSIDE, HUT, PAID, RANCH,
                         RETURN, RUN_PATH, RUN_TIME, SHEEP, SHEEP_HOME)
from world.regions import MAPS, Z, center
from rooms.room import Room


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
        self.choose(0, 'refuse', point)
        self.assertEqual(field.goal(0)['id'], EVIDENCE)
        self.inspect_bell(0)
        self.talk(0)
        self.choose(0, 'fight')
        self.assertEqual(field.fights[0].seats, [0])
        field.finish_trial(field.fights[0], 'A')
        self.assertEqual(field.life.coins, [79, 30])

    def win(self, seat):
        self.talk(seat)
        self.choose(seat, 'fight')
        self.field.finish_trial(self.field.fights[seat], 'A')

    def test_short_purse_loses_everything_and_gets_it_all_back(self):
        """不到 80 金币时阿响全部要走；拆穿后照实际付的数退回，读档以后也一样。"""
        field = self.start(solo=True)
        field.life.coins[0] = 51
        point = self.talk(0)
        self.assertIn('51', dict(point['buttons'])['pay'])
        self.choose(0, 'pay', point)
        self.assertEqual((0, '51'), (field.life.coins[0], field.flags[PAID]))
        field = self.restore()
        self.inspect_bell(0)
        self.assertIn('51 金币也该还了', self.talk(0)['text'])
        field.act(0, 'dismiss', None)
        self.win(0)
        self.assertEqual(51, field.life.coins[0])

    def test_empty_purse_has_no_pay_option_and_old_saves_refund_eighty(self):
        field = self.start(solo=True)
        field.life.coins[0] = 0
        self.assertEqual(['refuse'], [cmd for cmd, _ in self.talk(0)['buttons']])
        field.act(0, 'dismiss', None)
        # 旧存档只记了谁付的，没有数目：付的都是整 80。
        field.flags.update({CHOICE: '0', EVIDENCE: '羊铃的纸条和阿牧的证词'})
        self.win(0)
        self.assertEqual(80, field.life.coins[0])

    def test_herder_thanks_both_players_once(self):
        field = self.start()
        field.flags['road'] = '山路已经让开了。'
        field.life.bags[1]['bread'] = 3
        coins = field.life.coins[1]
        self.choose(0, 'refuse', self.talk(0))
        self.inspect_bell(0)
        self.win(0)
        self.assertEqual((2, 1), tuple(field.life.bags[0][k] for k in ('bread', 'charm')))
        # 2P 的面包已经满了：换成 10 金币，香囊照拿。
        self.assertEqual((3, 1, coins+10), (field.life.bags[1]['bread'], field.life.bags[1]['charm'], field.life.coins[1]))
        field.act(0, 'ok', None)
        self.assertIn('小穗的面粉', field.actions(0)['text'])
        field.ranch_won(0)
        self.assertEqual(1, field.life.bags[0]['charm'])

    def test_first_visit_calls_each_player_over_once(self):
        field = self.start()
        field.flags['road'] = '山路已经让开了。'
        gate = dict(to=RANCH, landing=(4, 24))
        for seat in (0, 1):
            field.players[seat].update(region=Z('windmill_meadow'), pos=center(58, 24))
            field.cross(seat, gate)
            self.assertEqual(CALL, field.actions(seat)['id'])
            field.act(seat, 'dismiss', None)
            self.assertEqual('叫不醒的小羊', field.goal(seat)['name'])
            self.assertTrue(field.nearest(seat, FRAUD)['call'])
            field.players[seat].update(region=Z('windmill_meadow'), pos=center(58, 24))
            field.cross(seat, gate)
            self.assertIsNone(field.panel[seat])

    def test_herder_walks_along_and_the_pair_run_off(self):
        field = self.start()
        herder = field.life.residents[HERDER]
        self.choose(1, 'refuse', self.talk(1))
        self.assertFalse(field.nearest(1, FRAUD)['call'])
        self.inspect_bell(1)
        field.tick(.05)
        self.assertEqual(HUT, herder.z)
        # 1P 在牧场、带路的 2P 还在屋里：先跟 1P；2P 一出门就改跟 2P。
        field.players[0].update(region=RANCH, pos=center(33, 30))
        field.tick(.05)
        self.assertEqual([['@'+str(HERDER_LOOK), 0]], field.trip_story(1)['escorts'])
        field.players[1].update(region=RANCH, pos=center(27, 22))
        field.tick(.05)
        self.assertEqual([['@'+str(HERDER_LOOK), 1]], field.trip_story(0)['escorts'])
        self.assertNotEqual(RANCH, herder.z)
        self.win(1)
        field.tick(.05)
        self.assertEqual([], field.trip_story(0)['escorts'])
        self.assertEqual((RANCH, *HERDER_BESIDE), field.life.post(HERDER))
        # 结算页没关：两人还站在原地，点不动也打不了。
        self.assertNotIn('flee', field.nearest(0, FRAUD))
        field.players[0].update(region=RANCH, pos=center(33, 30))
        field.act(0, 'site', FRAUD)
        self.assertIsNone(field.panel[0])
        field.act(1, 'ok', None)
        self.assertEqual(RUN_PATH, field.nearest(0, FRAUD)['flee']['path'])
        for _ in range(int(RUN_TIME/.05)+3):
            field.tick(.05)
        self.assertIsNone(field.nearest(0, FRAUD))
        # 人还在牧场时小卷和阿牧留在原地，都离开以后才回小屋门口。
        self.assertNotEqual(SHEEP_HOME, tuple(field.nearest(0, SHEEP)[k] for k in ('x', 'y')))
        for p in field.players:
            p.update(region=Z('windmill_meadow'), pos=center(58, 24))
        field.tick(.05)
        field.tick(.05)
        self.assertEqual((RANCH, *HERDER_OUTSIDE), field.life.post(HERDER))


if __name__ == '__main__':
    unittest.main()
