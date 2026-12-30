"""Neither trainer stands and watches: gifts, clues, treats and decisions reach both, once."""
import tempfile
import unittest
from unittest.mock import patch

from activities.life import GOODS, PEOPLE
from field.wild import Field
from reading import answer, hold, read_all
from stories import maple_town as town
from stories import valley
from stories.homeland import solve
from stories.meadow import MEADOW
from stories.ranch import CHOICE, EVIDENCE, FRAUD, PAID, RANCH
from stories.ranch_life import CARRY, KITE, KITE_KID, LETTER, WEAVER, WOOL
from rooms import saves
from test_mounts import put
from test_saves import restored, room
from world.places import SPOTS
from world.regions import GATES, MAPS, Z, center


def game(solo=False):
    f = Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], solo, seed=5)
    f.tide_story['active'] = True
    return f


def stand(f, key, seats=(0, 1), gap=1):
    s = SPOTS[key]
    for i in seats:
        put(f, i, s['z'], s['x'], s['y']+1+i*gap)


def buttons(f, i):
    return [cmd for cmd, _ in f.point_of(i)['buttons']]


class Finds(unittest.TestCase):
    def setUp(self):
        self.f = game()

    def test_reed_parcel_holds_balls_for_both_once(self):
        f = self.f
        f.life.bags[0]['balls'], f.life.bags[1]['balls'] = 30, 5
        solve(f, 0, 'reed', 'help')
        solve(f, 1, 'reed', 'help')
        self.assertEqual([30, 8], [b['balls'] for b in f.life.bags])
        self.assertIn('reed', f.flags)

    def test_reed_parcel_waits_while_nobody_has_room(self):
        f = self.f
        for bag in f.life.bags:
            bag['balls'] = 30
        solve(f, 0, 'reed', 'help')
        self.assertNotIn('reed', f.flags)

    def search(self, i, zone):
        f, z = self.f, Z(zone)
        x, y = MAPS[z]['inspect']
        dest = center(x, y+1)
        f.players[i].update(region=z, pos=list(dest))
        f.walk_to[i] = (dest, ('inspect', z))
        f.arrive(i)

    def test_a_clue_is_told_to_both_in_the_room(self):
        f, key = self.f, 'evidence:room.lighthouse'
        put(f, 1, Z('room.lighthouse'), 5, 5)
        self.search(0, 'room.lighthouse')
        texts = [f.point_of(i)['text'] for i in (0, 1)]
        self.assertEqual(texts[0], texts[1])
        for half in ('白漆', '签退'):
            self.assertIn(half, texts[1])
        self.assertIn('甲：', texts[0])
        self.assertTrue(all(key in row for row in f.seen))
        read_all(f)
        self.search(0, 'room.lighthouse')
        self.assertIsNone(f.panel[1])  # not told twice

    def test_a_friend_elsewhere_gets_their_half(self):
        f = self.f
        put(f, 1, RANCH, 20, 20)
        self.search(0, 'room.lighthouse')
        self.assertNotIn('签退', f.point_of(0)['text'])
        self.assertIn('签退', f.point_of(1)['text'])

    def test_small_remarks_reach_a_friend_beside_only(self):
        f = self.f
        for x, heard in ((22, True), (40, False)):
            f.notices[1] = None
            put(f, 0, RANCH, 20, 20)
            put(f, 1, RANCH, x, 20)
            f.share(0, '沙沙')
            self.assertEqual(heard, f.notices[1] is not None)

    def meet(self, n, gap=1, idle=2):
        f = self.f
        z, x, y = f.life.post(n)
        for i in (0, 1):
            put(f, i, z, x+i*gap, y+1)
        f.pressed_at[1] = f.now-idle
        f.life.speak(f, 0, n, False)
        return f.life.talk

    def test_a_resident_is_heard_by_both_once(self):
        f = self.f
        f.tide_story['active'] = False  # some residents then belong to the story
        n = next(n for n in range(len(PEOPLE)) if n not in GOODS)
        mine, other = self.meet(n)
        self.assertEqual(mine['text'], other['text'])
        f.act(1, 'bye', None)
        self.assertIsNone(self.meet(n)[1])  # the same words do not stop the friend twice

    def test_small_talk_stops_only_a_friend_who_stands_there_with_nothing_to_do(self):
        f = self.f
        f.tide_story['active'] = False
        n = next(n for n in range(len(PEOPLE)) if n not in GOODS)
        self.assertIsNone(self.meet(n, gap=5)[1])  # on the same picture, yet not in the talk
        self.assertIsNone(self.meet(n, idle=.2)[1])  # a key was just pressed: they are doing something
        self.assertFalse(f.busy(1))
        f.act(1, 'axis', [1, 0])
        self.assertIsNotNone(f.axis[1])  # and can go on
        self.assertIsNotNone(self.meet(n)[1])  # not lost: they hear it when they stand beside it

    def test_a_shop_opens_for_one_and_greets_the_other(self):
        mine, other = self.meet(3)
        self.assertTrue(mine['offers'])
        self.assertIsNone(other)
        self.assertEqual(mine['text'], self.f.notices[1][1])


class Treats(unittest.TestCase):
    def setUp(self):
        self.f = f = game()
        put(f, 0, RANCH, 20, 20)
        put(f, 1, RANCH, 40, 20)

    def test_one_treat_works_for_both_and_is_used_up_once(self):
        f = self.f
        for key in ('charm', 'compass', 'tonic', 'salve'):
            f.life.bags[0][key], f.life.bags[1][key] = 2, 1
            for _ in range(2):  # the second press finds it still at work
                f.act(0, 'use', ['use', key])
            self.assertEqual([1, 1], [b[key] for b in f.life.bags], key)
            self.assertEqual(f.life.effects[0][key], f.life.effects[1][key])
        f.life.bags[0]['bread'] = 2
        f.act(0, 'use', 'bread')
        f.act(0, 'use', 'bread')
        self.assertEqual(1, f.life.bags[0]['bread'])
        self.assertTrue(all(t > f.now for t in f.life.sprint))

    def test_a_friend_elsewhere_or_absent_gets_nothing(self):
        for away in ('map', 'offline', 'solo'):
            f = game(away == 'solo')
            put(f, 0, RANCH, 20, 20)
            put(f, 1, MEADOW if away == 'map' else RANCH, 22, 20)
            f.offline[1] = away == 'offline'
            f.life.bags[0].update(charm=1, bread=1)
            f.act(0, 'use', ['use', 'charm'])
            f.act(0, 'use', 'bread')
            self.assertIn('charm', f.life.effects[0])
            self.assertNotIn('charm', f.life.effects[1], away)
            self.assertLessEqual(f.life.sprint[1], f.now, away)


class Choices(unittest.TestCase):
    def setUp(self):
        self.f = f = game()
        for row in f.seen:
            row['ranch_call'] = 1

    def ranch(self, *coins):
        f = self.f
        f.flags['road'] = '1'
        f.life.coins[:] = coins
        stand(f, FRAUD)
        f.act(0, 'site', FRAUD)
        f.tick(.05)

    def test_one_press_does_not_pay(self):
        f = self.f
        self.ranch(50, 50)
        for i in (0, 1):
            f.act(i, 'resolve', [f.panel[i][1], 'pay'])
        self.assertNotIn(CHOICE, f.flags)
        hold(f, 'pay', 'refuse')
        self.assertNotIn(CHOICE, f.flags)
        self.assertEqual([50, 50], f.life.coins)

    def test_both_pay_half_and_get_it_back(self):
        for purse, shares in (((50, 50), (40, 40)), ((100, 10), (70, 10)), ((3, 100), (3, 77)),
                              ((20, 11), (20, 11)), ((41, 60), (40, 40)), ((0, 9), (0, 9))):
            with self.subTest(purse):
                self.f = f = game()
                f.seen[0]['ranch_call'] = f.seen[1]['ranch_call'] = 1
                self.ranch(*purse)
                hold(f, 'pay')
                self.assertEqual(','.join(map(str, shares)), f.flags[PAID])
                self.assertEqual([a-b for a, b in zip(purse, shares)], f.life.coins)
                f.flags[EVIDENCE] = '1'
                with patch.object(f, 'stow', lambda *a: 'x'):
                    f.ranch_won([0, 1])
                    f.ranch_won([0, 1])
                self.assertEqual(list(purse), f.life.coins)

    def test_payment_survives_a_reload(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            f.tide_story['active'] = True
            f.flags.update({'road': '1', CHOICE: 'both', PAID: '30,30', EVIDENCE: '1'})
            f.life.coins[:] = [0, 0]
            saves.checkpoint(r)
            g = restored(r.path).game.field
            g.ranch_won([])
            self.assertEqual([30, 30], g.life.coins)

    def test_alone_on_the_map_one_pays_alone(self):
        f = self.f
        f.flags['road'] = '1'
        f.life.coins[:] = [90, 90]
        stand(f, FRAUD)
        put(f, 1, MEADOW, 20, 20)
        f.act(0, 'site', FRAUD)
        f.act(0, 'resolve', [f.panel[0][1], 'pay'])
        self.assertEqual(('0', '80', [10, 90]), (f.flags[CHOICE], f.flags[PAID], f.life.coins))

    def test_bread_for_ampharos_is_given_by_both(self):
        f = self.f
        f.tide_story.update(accepted=True, heard=True, met=True)
        f.life.bags[0]['bread'], f.life.bags[1]['bread'] = 2, 1
        stand(f, 'lamplight', gap=0)
        f.act(0, 'site', 'lamplight')
        f.tick(.05)
        f.act(1, 'resolve', [f.panel[1][1], 'keep_bread'])
        self.assertEqual([None, None], f.tide_story['choice'])
        hold(f, 'give_bread')
        self.assertEqual(['give', 'give'], f.tide_story['choice'])
        self.assertEqual([0, 0], [b['bread'] for b in f.life.bags])

    def test_blanket_and_letter(self):
        f = self.f
        f.flags.update({**{k: '1' for k in WOOL}, KITE: '1'})
        for key, flag, cmd, item in ((WEAVER, CARRY, 'lamb', 'snack'),
                                     (KITE_KID, LETTER, 'fly', 'bait')):
            f.life.bags[0][item] = f.life.bags[1][item] = 0
            stand(f, key, gap=0)
            f.act(1, 'site', key)
            f.tick(.05)
            f.act(1, 'resolve', [f.panel[1][1], cmd])
            self.assertNotIn(flag, f.flags)
            hold(f, cmd)
            self.assertTrue(f.flags[flag].startswith(cmd))
            self.assertEqual(f.life.bags[0][item], f.life.bags[1][item])
            self.assertGreater(f.life.bags[1][item], 0)
            read_all(f)
            for i in (0, 1):
                f.act(i, 'dismiss', None)

    def test_snorlax_bread_or_flute(self):
        f = self.f
        f.flags['flute'] = '1'
        f.life.bags[1]['bread'] = 1
        stand(f, 'road', gap=0)
        f.act(0, 'site', 'road')
        f.tick(.05)
        self.assertEqual({'snack', 'help', 'coop'}, set(buttons(f, 0)))
        self.assertEqual({'snack', 'help', 'coop'}, set(buttons(f, 1)))
        f.act(0, 'resolve', [f.panel[0][1], 'snack'])
        self.assertNotIn('road_method', f.flags)
        hold(f, 'snack')
        self.assertEqual('bread', f.flags['road_method'])
        self.assertEqual(0, f.life.bags[1]['bread'])

    def test_snorlax_with_one_way_is_not_a_question(self):
        f = self.f
        f.flags['flute'] = '1'
        stand(f, 'road', gap=0)
        f.act(0, 'site', 'road')
        f.tick(.05)
        self.assertIsNone(f.joint(0))
        f.act(0, 'resolve', [f.panel[0][1], 'help'])
        self.assertEqual('flute', f.flags['road_method'])

    def test_solo_presses_once(self):
        f = game(True)
        f.flags.update({k: '1' for k in WOOL})
        stand(f, WEAVER, gap=0)
        f.act(0, 'site', WEAVER)
        self.assertIsNone(f.joint(0))
        f.act(0, 'resolve', [f.panel[0][1], 'ewe'])
        self.assertEqual('ewe:0', f.flags[CARRY])


class OneBox(unittest.TestCase):
    def test_a_gift_waits_until_both_have_heard_the_talk(self):
        f = game()
        f.flags.update({k: '1' for k in WOOL})
        stand(f, WEAVER, gap=0)
        f.act(0, 'site', WEAVER)
        f.tick(.05)
        hold(f, 'ewe')
        self.assertEqual([WEAVER]*2, [p and p[0] for p in f.panel])
        self.assertEqual(f.point_of(0)['text'], f.point_of(1)['text'])
        f.act(0, 'dismiss', None)
        f.act(1, 'dismiss', None)
        f.tick(.05)
        self.assertEqual(f.point_of(0)['text'], f.point_of(1)['text'])
        self.assertIn('谢礼', f.point_of(1)['text'])


class Lobby(unittest.TestCase):
    def test_one_answer_never_counts_for_the_friend(self):
        """Who is in the lobby and was upstairs is asked on a page of their own; nobody else is asked."""
        for zone, upstairs in ((town.LOBBY, True), (town.LOBBY, False), (RANCH, True)):
            with self.subTest(zone=zone, upstairs=upstairs):
                f = game()
                put(f, 0, town.LOBBY, 8, 8)
                put(f, 1, zone, 9, 8)
                f.town_set('maple_tour', 0)
                if upstairs:
                    f.town_set('maple_tour', 1)
                asked = zone == town.LOBBY and upstairs
                self.assertTrue(f.town_leaving(0, GATES[town.LOBBY][0]))
                self.assertEqual(asked, bool(f.panel[1]))
                answer(f, 0, 'yes')
                self.assertEqual('yes', f.flags[town.band_flag(0)])
                self.assertNotIn(town.band_flag(1), f.flags)
                if asked:
                    answer(f, 1, 'no')
                    self.assertEqual('no', f.flags[town.band_flag(1)])
                    self.assertEqual('yes', f.flags[town.band_flag(0)])


class Grave(unittest.TestCase):
    def lay(self, gap):
        f = game()
        f.flags[valley.FOX] = valley.LEAVE
        put(f, 0, valley.VALLEY, 20, 20)
        put(f, 1, valley.VALLEY, 20+gap, 20)
        with patch.object(f, 'valley_phase', lambda: 'rest'), \
                patch.object(f, 'valley_reach', lambda i, key: True):
            for i in (0, 0, 1):
                f.valley_resolve(i, valley.GRAVE, 'lay')
        return f

    def test_two_flowers(self):
        for gap in (1, 20):
            f = self.lay(gap)
            self.assertTrue(all(valley.LAID in row for row in f.seen))
            self.assertEqual([1, 1], [len(w) for w in f.words])


if __name__ == '__main__':
    unittest.main()
