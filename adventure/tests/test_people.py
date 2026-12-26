"""Cards of people in the journal: derived from existing progress only, shown once met, and valid
in every story.
"""
import unittest

from activities.life import KEEPERS, PEOPLE
from creatures.field_data import FORMS
from stories import people
from stories.lake import NET
from stories.ranch import CHOICE, FRAUD, TOGETHER
from transport.resources import WORLD
from world.places import GYM_STAFF
from world.regions import OUTDOORS, Z
from world.zones import ROOMS

import test_tide_story


class PeopleTests(unittest.TestCase):
    def field(self, solo=True):
        case = test_tide_story.TideStoryTest()
        self.addCleanup(case.doCleanups)
        return case.setup_game(solo)

    def texts(self, f, key, i=0):
        return [people.cards()[key]['moments'][n][-1] for n in people.met(f, i).get(key, [])]

    def test_every_card_is_complete(self):
        cards = people.cards()
        self.assertGreaterEqual(len(cards), 16)
        names = [c['name'] for c in cards.values()]
        self.assertEqual(len(names), len(set(names)))
        for key, c in cards.items():
            with self.subTest(card=key):
                self.assertTrue(0 <= c['zone'] < OUTDOORS)
                look = c['look']
                self.assertTrue(look in FORMS or look[0] == '@' if isinstance(look, str) else
                                0 <= (look if type(look) is int else look[0]) < 23)
                self.assertLessEqual(len(c['line']), 20)
                self.assertTrue(c['moments'])
                for m in c['moments']:
                    self.assertIn(len(m), (2, 3))
                    self.assertLessEqual(len(m[-1]), 32)
        self.assertEqual(Z('tide_town'), next(iter(cards.values()))['zone'])
        self.assertEqual(set(cards), set(WORLD['people']))
        self.assertNotIn('白川', str(cards))

    def test_everybody_on_the_ranch_has_a_look_of_their_own(self):
        """Outside and in the houses: two names never share look and clothes."""
        ranch = Z('ranch')
        homes = {OUTDOORS+n: row for n, row in enumerate(ROOMS) if row[0] == ranch}
        self.assertIn(Z('room.wind_gym'), homes)
        found = [(p[0], p[1]) for p in PEOPLE if p[3][0] == ranch]
        found += [(k[0], k[1:3]) for n, k in KEEPERS.items() if OUTDOORS+n in homes]
        found += [(s['name'], s['look']) for s in GYM_STAFF.values() if s['z'] in homes]
        found += [(c['name'], c['look']) for c in people.cards().values()
                  if c['zone'] == ranch and not isinstance(c['look'], str)]
        looks = {}
        for name, look in found:
            look = (look, '') if type(look) is int else tuple(look)
            looks.setdefault(look, set()).add(name)
        self.assertEqual({}, {look: names for look, names in looks.items() if len(names) > 1})
        self.assertGreater(len(looks), 11)
        # The two newest ones are seen nowhere else.
        for n in (21, 22):
            self.assertEqual(1, sum(look[0] == n for look in looks))

    def test_nobody_is_listed_before_they_are_met(self):
        f = self.field()
        self.assertEqual({}, people.met(f, 0))
        self.assertEqual({}, f.trip_view(0)['people'])
        f.flags[NET] = 'x'
        self.assertEqual({'lapras': [0]}, f.trip_view(0)['people'])

    def test_choices_and_shared_progress_pick_the_right_words(self):
        f = self.field(solo=False)
        f.flags.update({CHOICE: 'refused', FRAUD: 'x', 'farm_letter': 'mail:3'})
        self.assertEqual(2, len(self.texts(f, 'axiang')))
        self.assertIn('没骗成', self.texts(f, 'axiang')[0])
        for payer in ('0', '1', TOGETHER):
            f.flags[CHOICE] = payer
            for i in (0, 1):
                self.assertIn('拿走了', self.texts(f, 'axiang', i)[0])
        self.assertEqual(['帮我们把小豆的信捎上了邮船。'], self.texts(f, 'qiao'))
        f.tide_story['choice'] = ['keep', 'give']
        self.assertEqual(2, len(self.texts(f, 'ampharos', 1)))
        f.seen[1]['tide'] = '胜利'  # a gym the friend won: both know Haiyin
        self.assertIn('浪花徽章', self.texts(f, 'haiyin', 0)[0])
        f.keepsakes[0].append(dict(id='page'))
        self.assertIn('keepsake:page', people.facts(f, 0))
        self.assertNotIn('keepsake:page', people.facts(f, 1))

    def test_modules_can_add_to_the_same_card(self):
        one = {'a': dict(name='甲', look=1, zone=3, line='嗯', moments=[('x', '一')])}
        two = {'a': dict(name='甲', look=1, zone=3, line='嗯', moments=[('y', '二')])}
        self.assertEqual([('x', '一'), ('y', '二')], people.collect([one, two, {}])['a']['moments'])
        self.assertEqual([('x', '一')], one['a']['moments'])


if __name__ == '__main__':
    unittest.main()
