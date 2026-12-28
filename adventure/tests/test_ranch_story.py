import tempfile
import unittest
from pathlib import Path

from reading import answer, read_all
from rooms import saves
from rooms.room import Room
from stories import scenes
from stories.ranch import (
    CALL, CHOICE, EVIDENCE, FRAUD, HERDER, HERDER_BESIDE, HERDER_LOOK, HERDER_OUTSIDE, HUT,
    PAID, RANCH, RETURN, RUN_PATH, RUN_TIME, SHEEP, SHEEP_HOME,
)
from test_unread_talks import Talks
from world.places import SPOTS
from world.regions import MAPS, Z, cell, center, clear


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

    def inspect_bell(self, seat, end=True):
        field = self.field
        x, y = MAPS[HUT]['inspect']
        field.players[seat].update(region=HUT, pos=center(x, y+2))
        field.act(seat, 'interact', 'inspect')
        for _ in range(30):
            field.tick(.05)
            if field.panel[seat]:
                break
        point = field.actions(seat)
        self.assertEqual(point['id'], EVIDENCE)
        self.bell = [row['text'] for row in point['dialogue']]
        if end:
            field.act(seat, 'heard', point['ticket'])
        field.act(seat, 'dismiss', None)

    def restore(self):
        saves.checkpoint(self.room)
        new_room = Room()
        new_room.path = self.room.path
        self.assertTrue(saves.restore(new_room, 'partner'))
        self.room = new_room
        self.field = new_room.game.field
        return self.field

    def speakers(self, seat):
        return [row['speaker'] for row in self.field.actions(seat)['dialogue']]

    def test_a_friend_far_off_says_nothing_as_if_beside(self):
        """Both read the talk, but only who stands there speaks, in every page of it; the friend who
        walks up meanwhile changes nothing."""
        for host, far, silent in ((0, (6, 38), '乙'), (1, (6, 38), '甲'), (0, None, '')):
            self.setUp()
            field = self.start()
            x, y = far or (34, 30)
            field.players[1-host].update(region=RANCH, pos=center(x, y))
            self.talk(host)
            said = self.speakers(host)
            self.assertEqual(not silent, {'甲', '乙'} <= set(said))
            self.assertNotIn(silent, said)
            field.players[1-host]['pos'] = center(34, 30)
            self.assertEqual(said, self.speakers(host))

    def away(self, seat):
        """Closes what is open and sends this trainer to another map."""
        self.field.panel[:] = [None, None]
        self.field.tick(.05)
        self.field.players[seat].update(region=Z('tide_town'), pos=center(20, 20))

    def told(self, seat, end=True):
        """What A'Xiang says to this trainer alone, read to the last page or closed at once."""
        self.away(1-seat)
        point = self.talk(seat)
        if end:
            self.field.act(seat, 'heard', point['ticket'])
        self.assertEqual(point['dialogue'], self.field.actions(seat)['dialogue'])  # stays while open
        self.field.act(seat, 'dismiss', point['ticket'])
        return [row['text'] for row in point['dialogue']], [b[0] for b in point['buttons']]

    def test_each_trainer_hears_a_long_talk_to_its_end_once(self):
        field = self.start()
        whole = self.told(0, end=False)
        self.assertEqual(whole, self.told(0))  # closed at once is not heard
        short = self.told(0)
        self.assertLess(len(short[0]), len(whole[0]))
        self.assertEqual(whole[1], short[1])
        self.assertEqual(whole, self.told(1))  # the friend was not there
        self.choose(1, 'refuse', self.talk(1))
        field.panel[:] = [None, None]
        self.inspect_bell(0)
        for seat in (0, 1):
            for end in (False, True):
                self.assertTrue(any('起来吃草' in text for text in self.told(seat, end)[0]))
            again, buttons = self.told(seat)
            self.assertFalse(any('起来吃草' in text for text in again))
            self.assertIn('fight', buttons)
        field = self.restore()
        self.assertFalse(any('起来吃草' in text for text in self.told(1)[0]))
        field.seen[1].pop('told:ranch_expose')  # a save from before knows nothing about it
        self.assertTrue(any('起来吃草' in text for text in self.told(1)[0]))

    def test_the_clue_of_the_bell_is_told_to_the_end_too(self):
        field = self.start()
        self.choose(0, 'refuse', self.talk(0))
        for seat, end, clue in ((0, False, True), (0, True, True), (0, True, False), (1, True, True), (1, True, False)):
            self.away(1-seat)
            self.inspect_bell(seat, end)
            self.assertEqual(clue, any('是我。我刚给小卷梳完毛' in text for text in self.bell), (seat, end))
        # Amu is out with the friend: he says nothing in the hut, what he found out is told all the same.
        field.seen[1].pop('told:ranch_clue')
        self.away(1)
        field.players[0].update(region=RANCH, pos=center(34, 30))
        self.inspect_bell(1)
        self.assertTrue(any('纸条是阿牧写的' in text for text in self.bell))
        self.assertNotIn('told:ranch_clue', field.seen[1])

    def test_the_clue_comes_back_with_amu_when_the_connection_broke(self):
        field = self.start()
        self.choose(0, 'refuse', self.talk(0))
        self.away(1)
        x, y = MAPS[HUT]['inspect']
        field.players[0].update(region=HUT, pos=center(x, y+2))
        self.assertTrue(field.ranch_evidence(0))
        before = field.actions(0)
        self.assertTrue(any('是我。我刚给小卷梳完毛' in row['text'] for row in before['dialogue']))
        field.talk_left(0)
        field.panel[0] = None
        # Meanwhile the friend is on the ranch, so Amu could be out with them.
        field.players[1].update(region=RANCH, pos=center(34, 30))
        field.players[0]['moving'] = False
        field.talk_back(0)
        after = field.actions(0)
        self.assertGreater(after['ticket'], before['ticket'])
        self.assertEqual(before['dialogue'], after['dialogue'])
        # Heard to its end and closed, it stays away.
        field.act(0, 'heard', after['ticket'])
        field.act(0, 'dismiss', after['ticket'])
        field.talk_left(0)
        field.talk_back(0)
        self.assertIsNone(field.panel[0])

    def test_what_an_old_save_has_done_is_not_told_from_the_start(self):
        field = self.start()
        for flag, name in ((CHOICE, 'ranch_offer'), (EVIDENCE, 'ranch_clue'), (FRAUD, 'ranch_expose'), ('farm_reply', 'farm_reply')):
            for seat in (0, 1):
                field.seen[seat].pop('told:'+name, None)
            field.flags.pop(flag, None)
            field.load_long(None)
            self.assertFalse(field.heard_long(0, name), name)
            field.flags[flag] = '1'
            field.load_long([name])  # a save that knows this talk has written down who heard it
            self.assertFalse(field.heard_long(0, name), name)
            field.load_long(None)
            self.assertTrue(field.heard_long(0, name) and field.heard_long(1, name), name)

    def test_trainers_walk_round_everybody_the_story_draws(self):
        field = self.start()
        cells = lambda: {cell(p) for p in field.people(RANCH)}
        self.assertLessEqual({(33, 29), (34, 29), (33, 32), (44, 29)}, cells())  # the two, the lamb and the ewe
        for spot in ((33, 29), (33, 32), (44, 29)):
            self.assertIn(spot, field.people_cells(RANCH))
        self.choose(0, 'refuse', self.talk(0))
        self.inspect_bell(0)
        self.choose(0, 'fight', self.talk(0))
        field.flags[FRAUD] = '1'
        self.assertNotIn((34, 29), cells())  # they have run away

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
        field.act(1, 'heard', self.talk(1)['ticket'])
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

    def test_nothing_wild_comes_between_while_they_run_off(self):
        """From the moment the result is closed until they are gone; never without a spectator."""
        field = self.start()
        self.choose(0, 'refuse', self.talk(0))
        self.inspect_bell(0)
        self.win(0)
        self.assertFalse(field.egg_stage())
        field.results = [None, None]
        field.ranch_flee()
        self.assertTrue(field.egg_stage())
        self.assertTrue(field.left_alone(0))
        # Whoever won is part of it, the friend only close to where the two are at that moment.
        field.players[0].update(region=RANCH, pos=center(58, 8))
        field.players[1].update(region=RANCH, pos=center(33, 20))
        self.assertTrue(scenes.hushed(field, 0))
        self.assertEqual('', scenes.hushed(field, 1))
        field.players[1]['pos'] = center(33, 30)
        self.assertTrue(scenes.hushed(field, 1))
        field.offline = [True, True]
        self.assertFalse(field.egg_stage())
        field.offline = [False, False]
        field.now += RUN_TIME+.1
        field.tick_ranch()
        self.assertFalse(field.egg_stage())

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
            else:  # whoever follows later hears it as well, once
                self.assertEqual(CALL, field.actions(seat)['id'])
                field.act(seat, 'dismiss', None)
            self.assertEqual('有人在喊', field.goal(seat)['name'])
            self.assertTrue(field.nearest(seat, FRAUD)['call'])
            field.players[seat].update(region=Z('windmill_meadow'), pos=center(58, 24))
            field.cross(seat, gate)
            field.players[seat]['pos'] = center(24, 26)
            field.tick(.05)
            self.assertIsNone(field.panel[seat])

    def test_first_visit_scene_opens_for_a_friend_on_the_same_map(self):
        field = self.start()
        field.flags['road'] = '山路已经让开了。'
        # He waves at both of them, and each has the note in the journal once.
        for seat, at in ((0, (24, 26)), (1, (25, 27))):
            field.players[seat].update(region=RANCH, pos=center(*at))
        field.tick(.05)
        self.assertEqual([CALL, CALL], [field.actions(i)['id'] for i in (0, 1)])

    def test_who_sees_him_from_the_other_side_answers_too(self):
        for at, said in (((42, 29), {'乙'}), ((58, 8), {'甲'})):
            with self.subTest(at):
                field = self.start()
                field.players[0].update(region=RANCH, pos=center(24, 26))
                field.players[1].update(region=RANCH, pos=center(*at))
                field.ticket += 1
                field.panel[0] = (CALL, field.ticket)
                self.assertEqual(said, {row['speaker'] for row in field.actions(0)['dialogue']} & {'甲', '乙'})

    def notes(self, seat, words):
        return sum(words in str(row) for row in self.field.log[seat])

    def test_he_waves_at_nobody_who_is_far_away(self):
        field = self.start()
        field.players[0].update(region=RANCH, pos=center(24, 26))
        field.players[1].update(region=RANCH, pos=center(58, 8))
        for _ in range(5):
            field.tick(.05)
        self.assertEqual(CALL, field.panel[0][0])
        self.assertIsNone(field.panel[1])
        self.assertEqual([0], field.trip_story(1)['ranch']['called'])  # both pages know whose view turns
        self.assertEqual((1, 0), (self.notes(0, '着急地喊人'), self.notes(1, '着急地喊人')))
        field.players[1]['pos'] = center(26, 27)
        field.tick(.05)
        self.assertEqual(CALL, field.panel[1][0])
        self.assertEqual((1, 1), (self.notes(0, '着急地喊人'), self.notes(1, '着急地喊人')))

    def test_a_friend_who_is_reading_gets_the_call_later_and_one_note(self):
        field = self.start()
        for seat in (0, 1):
            field.players[seat].update(region=RANCH, pos=center(30-seat, 22))
        field.inspect(1, 'farm_board')
        for _ in range(3):
            field.tick(.05)
        self.assertEqual('farm_board', field.panel[1][0])
        for _ in range(3):
            for seat in (0, 1):
                field.act(seat, 'dismiss', None)
            field.tick(.05)
        self.assertEqual((1, 1), (self.notes(0, '着急地喊人'), self.notes(1, '着急地喊人')))

    def lose(self, seat, outcome):
        self.field.act(seat, 'heard', self.talk(seat)['ticket'])  # the choice is on the last page
        self.choose(seat, 'fight')
        self.field.finish_trial(self.field.fights[seat], outcome)
        self.field.act(seat, 'ok', None)

    def test_a_lost_or_broken_off_battle_is_remembered(self):
        for outcome, words in (('B', '让着你们'), ('retreat', '跑什么')):
            self.setUp()
            field = self.start(solo=True)
            self.choose(0, 'refuse', self.talk(0))
            self.inspect_bell(0)
            self.assertEqual(10, len(self.talk(0)['dialogue']))
            field.act(0, 'dismiss', None)
            self.lose(0, outcome)
            field = self.restore()
            again = self.talk(0)
            self.assertIn(words, again['text'])
            self.assertEqual(3, len(again['dialogue']))
            field.act(0, 'dismiss', None)
            # Curly is awake in the picture, so it is awake in the words.
            field.players[0]['pos'] = center(33, 33)
            field.inspect(0, SHEEP)
            self.assertTrue(field.nearest(0, SHEEP)['awake'])
            self.assertNotIn('打盹', field.actions(0)['text'])
            field.act(0, 'dismiss', None)

    def test_who_comes_after_a_lost_battle_still_hears_him_exposed(self):
        for outcome, words in (('B', '让着你们'), ('retreat', '跑什么')):
            self.setUp()
            self.start()
            self.choose(0, 'refuse', self.talk(0))
            self.inspect_bell(0)
            self.away(1)
            self.lose(0, outcome)
            for seat, end, exposed in ((0, True, False), (1, False, True), (1, True, True), (1, True, False), (0, True, False)):
                said = self.told(seat, end)[0]
                self.assertEqual(exposed, any('怎么叫都叫不醒' in text for text in said), (outcome, seat, end))
                self.assertTrue(any(words in text for text in said))
                self.assertFalse(any('打了个哈欠' in text for text in said))  # the lamb is up already
            # The short words alone are no exposure heard.
            self.field.seen[1].pop('told:ranch_expose')
            point = self.talk(0)
            self.field.act(0, 'heard', point['ticket'])
            self.assertNotIn('told:ranch_expose', self.field.seen[1])

    def test_a_friend_on_another_map_is_not_thanked_later(self):
        field = self.start()
        self.choose(0, 'refuse', self.talk(0))
        self.inspect_bell(0)
        self.away(1)
        self.win(0)
        self.assertEqual(['due', None], [seen.get(RETURN) for seen in field.seen])

    def test_a_restart_before_the_result_is_closed_keeps_the_thanks(self):
        field = self.start(solo=True)
        self.choose(0, 'refuse', self.talk(0))
        self.inspect_bell(0)
        self.win(0)
        field = self.restore()
        field.players[0].update(region=RANCH, pos=center(33, 31))
        for _ in range(4):
            field.tick(.05)
        self.assertEqual(RETURN, field.panel[0] and field.panel[0][0])
        field.act(0, 'dismiss', None)
        field.tick(.05)
        self.assertIsNone(field.panel[0])

    def test_no_sun_at_night_or_in_the_rain(self):
        from activities.life import HOUR
        field = self.start(solo=True)
        for hour, sky in ((23, '晴'), (12, '小雨')):
            field.life.offset += (hour-field.life.hour(field.now)) % 24*HOUR
            field.sky = sky
            field.players[0].update(region=RANCH, pos=center(33, 33))
            field.inspect(0, SHEEP)
            self.assertNotIn('太阳', field.actions(0)['text'])
            field.act(0, 'dismiss', None)
        field.flags.update({CHOICE: '0', PAID: '80', EVIDENCE: '1'})
        self.assertNotIn('太阳', self.talk(0)['text'])

    def test_the_bell_tells_its_story_once(self):
        field = self.start(solo=True)
        self.choose(0, 'refuse', self.talk(0))
        x, y = MAPS[HUT]['inspect']
        said = []
        for _ in range(2):
            field.players[0].update(region=HUT, pos=center(x, y+1))
            field.act(0, 'interact', 'inspect')
            for _ in range(30):
                field.tick(.05)
            said.append(field.actions(0))
            field.act(0, 'heard', said[-1]['ticket'])
            field.act(0, 'dismiss', None)
        self.assertEqual(6, len(said[0]['dialogue']))
        self.assertLess(len(said[1]['dialogue']), 3)
        # While Amu waits outside with the friend, he does not speak in here.
        field.solo = False
        field.players[1].update(region=RANCH, pos=center(28, 24))
        self.assertIsNotNone(field.ranch_follow())
        field.act(0, 'interact', 'inspect')
        for _ in range(30):
            field.tick(.05)
        self.assertNotIn('阿牧', {row['speaker'] for row in field.actions(0)['dialogue']})

    def test_amu_has_words_of_his_own_afterwards(self):
        from activities.life import HOUR
        field = self.start(solo=True)
        field.flags.update({CHOICE: 'refused', EVIDENCE: '1', FRAUD: '1'})
        field.life.offset += (10-field.life.hour(field.now)) % 24*HOUR
        said = []
        for day in range(4):
            field.tick(.05)
            amu = field.life.residents[HERDER]
            field.players[0].update(region=RANCH, pos=[amu.pos[0], amu.pos[1]+24])
            field.act(0, 'interact', dict(talk=HERDER))
            for _ in range(20):
                field.tick(.05)
            said.append(field.life.talk[0]['text'] if field.life.talk[0] else field.actions(0)['text'])
            field.life.talk[0] = field.panel[0] = None
            field.life.offset += 24*HOUR
        self.assertIn('纸伞', said[0])
        self.assertTrue(any('刚梳完一只' in words for words in said[1:]), said)

    def test_the_same_words_never_come_twice_in_a_row(self):
        from activities.life import HOUR
        field = self.start(solo=True)
        field.flags.update({CHOICE: 'refused', EVIDENCE: '1', FRAUD: '1'})
        for hour in (10, 17.2, 22):
            field.life.offset += (hour-field.life.hour(field.now)) % 24*HOUR
            field.players[0].update(region=RANCH, pos=center(SHEEP_HOME[0], SHEEP_HOME[1]+1))
            field.tide_open(0, RETURN)
            before = field.actions(0)['text']
            field.act(0, 'dismiss', None)
            for _ in range(4):
                field.inspect(0, SHEEP)
                text = field.actions(0)['text']
                field.act(0, 'heard', field.panel[0][1])
                field.act(0, 'dismiss', None)
                self.assertNotEqual(before.splitlines()[-1], text.splitlines()[-1])
                self.assertNotIn('又睡着了。你看', text)
                before = text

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
        self.assertEqual(first, field.actions(0)['text'])  # closed at once is not heard
        field.act(0, 'heard', field.panel[0][1])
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
        self.assertIsNone(field.panel[0])  # a finished battle blocks nobody else: one line tells what comes
        self.assertIn('看完战果', field.notices[0][1])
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


    def test_amu_stands_where_nobody_hides_the_other(self):
        """From all sides, the friend beside: before the battle and after it."""
        field, around = self.start(), [(33, 27), (34, 28), (35, 29), (34, 30), (33, 30), (32, 30), (31, 29), (32, 28), (33, 31), (32, 31)]
        for x, y in around:
            for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                field.players[0].update(region=RANCH, pos=center(x, y))
                field.players[1].update(region=RANCH, pos=center(x+dx, y+dy))
                field.ranch_room()
                u, v = center(*field.ranch_beside)
                self.assertTrue(clear((u, v), RANCH))
                for p in field.players:
                    a, b = p['pos']
                    self.assertTrue(abs(a-u) >= 20 or abs(b-v) >= 46, (x, y, dx, dy, field.ranch_beside))
        # It is told to the page, and he stays there while the place is free.
        there = field.ranch_beside
        self.assertEqual(there, field.trip_story(0)['ranch']['beside'])
        field.players[0]['pos'] = field.players[1]['pos'] = center(20, 30)
        field.ranch_room()
        self.assertEqual(there, field.ranch_beside)


class Thanks(Talks):
    """Amu thanks both once: also a friend who had the box with the gift open while the winner heard it."""
    async def won(self):
        f = await self.start()
        for i in (0, 1, 0, 1):
            if f.panel[i]:
                self.read(i)
        self.assertEqual([None, None], f.panel)
        f.tide_story['active'] = True
        f.grace[:] = [f.now+9999]*2
        f.flags.update({CHOICE: 'refused', EVIDENCE: '1'})
        for i in (0, 1):
            f.seen[i][CALL] = 1
            f.players[i].update(region=RANCH, pos=center(32+i, 30), moving=False)
        self.steps(2)
        f.act(0, 'site', FRAUD)
        self.steps()
        f.act(0, 'heard', f.panel[0][1])
        answer(f, 0, 'fight')
        f.finish_trial(f.fights[0], 'A')
        self.steps()
        # Nobody is thanked while the result is open: first the two run away.
        self.assertEqual([None, None], [self.key(0), self.key(1)])
        self.assertEqual(['due', 'due'], [seen[RETURN] for seen in f.seen])

    def close(self, i):
        self.press('dismiss', self.field.panel[i][1], i)
        self.steps(2)

    def once_each(self):
        heard = [0, 0]
        for _ in range(6):
            for i in (0, 1):
                if self.field.panel[i]:
                    self.press('dismiss', self.field.panel[i][1], i)
            self.steps(2)
            heard = [n+(self.key(i) == RETURN) for i, n in enumerate(heard)]
        self.assertEqual([None, None], self.field.panel)
        self.assertEqual([1, 1], [seen[RETURN] for seen in self.field.seen])
        return heard

    async def test_both_hear_it_together(self):
        await self.won()
        self.press('ok')
        self.steps(.3)
        self.assertEqual((RETURN, RETURN, 0), (self.key(0), self.key(1), self.field.listen[1]))
        self.assertEqual([0, 0], self.once_each())

    async def test_the_winner_comes_back_while_the_friend_has_the_gift_open(self):
        await self.won()
        self.drop(0)
        self.steps()
        self.assertEqual('word', self.key(1))
        await self.back(0)
        if self.field.results[0]:
            self.press('ok')
        self.steps(2)
        self.assertEqual((RETURN, 'word'), (self.key(0), self.key(1)))
        self.close(0)
        self.close(1)
        self.assertEqual(RETURN, self.key(1))
        self.assertNotEqual(RETURN, self.key(0))  # they have read it
        self.assertEqual([0, 0], self.once_each())

    async def test_the_friend_hears_it_before_the_winner_is_back(self):
        await self.won()
        self.drop(0)
        self.steps()
        self.close(1)
        self.assertEqual(RETURN, self.key(1))
        self.close(1)
        await self.back(0)
        if self.field.results[0]:
            self.press('ok')
        self.steps(2)
        self.assertEqual(RETURN, self.key(0))
        self.assertNotEqual(RETURN, self.key(1))
        self.assertEqual([0, 0], self.once_each())

    async def test_after_a_restart_too(self):
        await self.won()
        self.room.save()
        await self.restart((0, 1))
        self.steps(2)
        self.assertEqual((RETURN, RETURN), (self.key(0), self.key(1)))
        self.assertEqual([0, 0], self.once_each())


if __name__ == '__main__':
    unittest.main()
