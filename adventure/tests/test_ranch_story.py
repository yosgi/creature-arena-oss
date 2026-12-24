import tempfile
import unittest
from pathlib import Path

from reading import answer, read_all
from rooms import saves
from rooms.room import Room
from stories.ranch import (
    CALL, CHOICE, EVIDENCE, FRAUD, HERDER, HERDER_BESIDE, HERDER_LOOK, HERDER_OUTSIDE, HUT,
    PAID, RANCH, RETURN, RUN_PATH, RUN_TIME, SHEEP, SHEEP_HOME,
)
from world.places import SPOTS
from world.regions import MAPS, Z, center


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
        if self.field.joint(seat):
            return answer(self.field, seat, command)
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

    def test_other_seat_can_investigate_and_win_and_each_gets_their_share_back(self):
        field = self.start()
        field.life.coins[:] = [80, 100]
        payer = self.talk(0)
        stale = self.talk(1)
        self.choose(0, 'pay', payer)
        field.act(1, 'resolve', [stale['ticket'], 'pay'])
        self.assertEqual(field.life.coins, [40, 60])
        field = self.restore()
        self.assertEqual(field.life.coins, [40, 60])

        self.inspect_bell(1)
        self.assertEqual(field.goal(0)['id'], FRAUD)
        self.talk(1)
        self.choose(1, 'fight')
        field.finish_trial(field.fights[1], 'B')
        self.assertEqual(field.life.coins, [40, 60])
        self.assertNotIn(FRAUD, field.flags)
        field.act(1, 'ok', None)
        self.assertIn('让着你们', self.talk(1)['text'])  # not everything from the beginning
        self.assertTrue(field.nearest(1, SHEEP)['awake'])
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
        """With fewer than 80 coins Axiang takes everything. After he is exposed exactly the
        amount paid comes back, also after loading.
        """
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
        # An old save only knows who paid, not how much: it was always 80.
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
        # 2P has no room for more bread: 10 coins instead, and the sachet as usual.
        self.assertEqual((3, 1, coins+10),
                         (field.life.bags[1]['bread'], field.life.bags[1]['charm'],
                          field.life.coins[1]))
        field.act(0, 'ok', None)
        self.assertIn('小穗的面粉', field.actions(0)['text'])
        field.ranch_won([0])
        self.assertEqual(1, field.life.bags[0]['charm'])

    def test_first_visit_calls_the_team_over_once(self):
        field = self.start()
        field.flags['road'] = '山路已经让开了。'
        gate = dict(to=RANCH, landing=(4, 24))
        for seat in (0, 1):
            field.players[seat].update(region=Z('windmill_meadow'), pos=center(58, 24))
            field.cross(seat, gate)
            field.tick(.05)
            self.assertIsNone(field.panel[seat])  # nobody to be seen from the gate
            field.players[seat]['pos'] = center(24, 26)
            field.tick(.05)
            if seat == 0:
                self.assertEqual(CALL, field.actions(seat)['id'])
                field.act(seat, 'dismiss', None)
            # Whoever follows later is not told the same again.
            self.assertIsNone(field.panel[seat])
            self.assertEqual('叫不醒的小羊', field.goal(seat)['name'])
            self.assertTrue(field.nearest(seat, FRAUD)['call'])
            field.players[seat].update(region=Z('windmill_meadow'), pos=center(58, 24))
            field.cross(seat, gate)
            field.players[seat]['pos'] = center(24, 26)
            field.tick(.05)
            self.assertIsNone(field.panel[seat])

    def test_first_visit_scene_opens_for_a_friend_on_the_same_map(self):
        field = self.start()
        field.flags['road'] = '山路已经让开了。'
        field.players[1].update(region=RANCH, pos=center(30, 24))
        field.players[0].update(region=Z('windmill_meadow'), pos=center(58, 24))
        field.seen[1][CALL] = 1  # 2P alone would hear it at once
        field.cross(0, dict(to=RANCH, landing=(4, 24)))
        del field.seen[1][CALL]
        field.players[1]['pos'] = center(50, 24)
        field.players[0]['pos'] = center(24, 26)
        field.tick(.05)
        self.assertEqual([CALL, CALL], [field.actions(i)['id'] for i in (0, 1)])

    def test_a_parasol_that_is_not_amus(self):
        """Xiaomang leaves it over the lamb; Amu wonders about it once."""
        field = self.start(solo=True)
        field.flags.update({CHOICE: 'refused', EVIDENCE: '1', FRAUD: '1'})
        field.players[0].update(region=RANCH, pos=center(SHEEP_HOME[0], SHEEP_HOME[1]+1))
        field.inspect(0, SHEEP)
        first = field.actions(0)['text']
        self.assertIn('纸伞', first)
        self.assertEqual(first, field.actions(0)['text'])
        field.act(0, 'dismiss', None)
        field.inspect(0, SHEEP)
        self.assertNotIn('纸伞', field.actions(0)['text'])

    def test_herder_walks_along_and_the_pair_run_off(self):
        field = self.start()
        herder = field.life.residents[HERDER]
        self.choose(1, 'refuse', self.talk(1))
        self.assertFalse(field.nearest(1, FRAUD)['call'])
        self.inspect_bell(1)
        field.tick(.05)
        self.assertEqual(HUT, herder.z)
        # 1P is on the ranch while 2P, who leads the way, is still indoors: follow 1P first, and
        # 2P as soon as they come out.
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
        # The result is still open: both stand where they were, and nothing can be pressed or
        # fought.
        self.assertNotIn('flee', field.nearest(0, FRAUD))
        field.players[0].update(region=RANCH, pos=center(33, 30))
        field.act(0, 'site', FRAUD)
        self.assertEqual('help_friend', field.panel[0][0])
        field.act(0, 'dismiss', None)
        self.assertIsNone(field.panel[0])
        field.act(1, 'ok', None)
        self.assertEqual(RUN_PATH, field.nearest(0, FRAUD)['flee']['path'])
        for _ in range(int(RUN_TIME/.05)+3):
            field.tick(.05)
        self.assertIsNone(field.nearest(0, FRAUD))
        # While anyone is on the ranch Xiaojuan and Amu stay; they return to the hut door after
        # both have left.
        self.assertNotEqual(SHEEP_HOME, tuple(field.nearest(0, SHEEP)[k] for k in ('x', 'y')))
        for p in field.players:
            p.update(region=Z('windmill_meadow'), pos=center(58, 24))
        field.tick(.05)
        field.tick(.05)
        self.assertEqual((RANCH, *HERDER_OUTSIDE), field.life.post(HERDER))


if __name__ == '__main__':
    unittest.main()
