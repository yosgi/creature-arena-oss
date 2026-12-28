"""One story for two trainers: wins, badges, searched rooms, signposts and what lies in the bags."""
import unittest

from battle.trials import Trial
from creatures.field_data import FORMS
from field.wild import Field
from i18n import say
from world.places import SPOTS
from world.regions import Z, center


def field(solo=False):
    return Field([dict(partner=0), dict(partner=1)], solo, seed=3)


class Records(unittest.TestCase):
    def win(self, f, i, key, outcome='A'):
        s = SPOTS[key]
        f.players[i].update(region=s['z'], pos=center(s['x'], s['y']+1))
        f.begin_trial(i, key, False)
        self.assertIsInstance(f.fights[i], Trial)
        f.finish(i, outcome)
        f.close_result(i)

    def test_a_badge_won_alone_belongs_to_both(self):
        f = field()
        coins, xp = f.life.coins[1], f.books[1][0]['xp']
        self.win(f, 0, 'tide', 'B')
        self.assertEqual([0, 0], [f.badge_count(i) for i in (0, 1)])
        self.win(f, 0, 'tide')
        self.assertEqual([1, 1], [f.badge_count(i) for i in (0, 1)])
        self.assertEqual(f.level_cap(0), f.level_cap(1))
        self.assertIn(SPOTS['tide']['badge'], f.notices[1][1])
        # The prize and the experience stay with the one who fought.
        self.assertEqual((coins, xp), (f.life.coins[1], f.books[1][0]['xp']))
        # Both see the rematch now, not one of them the gym and the other the rematch.
        for i in (0, 1):
            self.assertEqual(['tide_rematch'], [s['id'] for s in f.spots_for(i, SPOTS['tide']['z'])
                                                if s['id'].startswith('tide')])

    def test_the_ai_companion_keeps_its_own_record(self):
        f = field(solo=True)
        self.win(f, 0, 'tide')
        self.assertEqual([1, 0], [f.badge_count(i) for i in (0, 1)])

    def test_searched_rooms_and_their_two_halves(self):
        f = field()
        room = Z('room.lighthouse')
        f.players[0].update(region=room, pos=center(5, 3))
        f.walk_to[0] = (center(5, 3), ('inspect', room))
        f.arrive(0)
        self.assertEqual([{room}, {room}], f.finds)
        halves = [row['evidence:room.lighthouse'] for row in f.seen]
        self.assertIn('白漆', halves[0])
        self.assertIn('签退', halves[1])

    def test_the_story_stays_in_the_album_and_wild_battles_are_no_part_of_it(self):
        """The log kept a hundred lines and showed thirty: after a dozen wild battles the lake was gone."""
        f = field()
        f.record(0, '水君走过湖面。')
        for n in range(150):
            f.record(0, '第%d件事。' % n)
            f.record(0, '水君走过湖面。')
        f.add_mon(0, dict(f.books[1][0]), source='throw')
        self.win(f, 0, 'tide', 'B')
        lines = [str(line) for line in f.log[0]]
        self.assertEqual(1, lines.count('水君走过湖面。'))
        self.assertIn('第149件事。', lines[-1])
        self.assertEqual(30, len(f.memories(0)))
        f.act(0, 'here', ['menu', True])
        self.assertIn('水君走过湖面。', f.view(0)['trip']['log'])
        f.act(0, 'here', ['menu', False])
        self.assertEqual(30, len(f.view(0)['trip']['log']))

    def test_an_old_save_loses_its_wild_battles_and_nothing_else(self):
        f = field()
        wild = say('击败了{mon}', mon=FORMS['squirtle'])
        f.log[0] = ['解锁了路牌', wild, '水君走过湖面。', wild, '击败了我们的劲敌']
        f.clean_party()
        self.assertEqual(['解锁了路牌', '水君走过湖面。', '击败了我们的劲敌'], f.log[0])

    def test_items_are_taken_from_both_bags_own_first(self):
        f = field()
        f.life.bags[0]['bread'], f.life.bags[1]['bread'] = 1, 2
        self.assertFalse(f.team_take(0, 'bread', 4))
        self.assertEqual([1, 2], [bag['bread'] for bag in f.life.bags])
        self.assertTrue(f.team_take(0, 'bread', 2))
        self.assertEqual([0, 1], [bag['bread'] for bag in f.life.bags])
        self.assertIn('好友用了', f.notices[1][1])
        solo = field(solo=True)
        solo.life.bags[1]['bread'] = 3
        self.assertFalse(solo.team_take(0, 'bread', 1))

    def test_old_saves_become_one_story(self):
        f = field()
        f.seen[0].update({'tide': '胜利', 'firstDuel': 'x', 'caught:lapras': True,
                          'trail:elite9': 2, 'elite9': 'y', 'sea:tide_bottle': '找到了'})
        f.seen[1].update({'tide': '海音', 'wind': '胜利'})
        f.settle_records()
        self.assertEqual([2, 2], [f.badge_count(i) for i in (0, 1)])
        self.assertNotIn('firstDuel', f.seen[1])
        self.assertNotIn('caught:lapras', f.seen[1])
        self.assertEqual([2, 2], [f.trail_stage(i, 'elite9') for i in (0, 1)])
        self.assertEqual(3, f.life.bags[1]['bait'])
        f.settle_records()
        self.assertEqual(3, f.life.bags[1]['bait'])
        solo = field(solo=True)
        solo.seen[1]['wind'] = '胜利'
        solo.settle_records()
        self.assertNotIn('wind', solo.seen[0])


if __name__ == '__main__':
    unittest.main()
