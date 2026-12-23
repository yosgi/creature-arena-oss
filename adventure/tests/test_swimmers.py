import json
import math
import unittest
from collections import Counter
from random import Random

from activities import fishing
from activities.fishing import outcome
from creatures.field_data import FAMILY, FORMS, LINES
from field.catalog import WORLD
from transport.resources import FILES
from world import swimmers
from world.regions import MAPS, Z

LAKE = Z('starfall_lake')


class Swimmers(unittest.TestCase):
    def test_every_fish_stays_in_the_water(self):
        rows = MAPS[LAKE]['rows']
        for s in swimmers.SCHOOLS:
            for n in range(360):
                for wide in (1, .84):
                    x = s['x']+.5+math.cos(math.radians(n))*s['rx']*wide
                    y = s['y']+.5+math.sin(math.radians(n))*s['ry']*wide
                    self.assertEqual('~', rows[int(y)][int(x)],
                                     (s['form'], round(x, 1), round(y, 1)))

    def test_every_fish_can_be_drawn_caught_and_raised(self):
        for s in swimmers.SCHOOLS:
            key = s['form']
            self.assertIn(key, FORMS)
            self.assertIn(key, FAMILY)
            self.assertIn(s['tier'], fishing.RANKS)
            for form in LINES[key]:
                self.assertTrue(any(f'/{p}{form}Walk.png' in FILES for p in ('wild_', ''))
                                or key == 'dratini', form)
        self.assertEqual(WORLD['swimmers'], json.loads(json.dumps(swimmers.SCHOOLS)))

    def test_day_and_night_schools(self):
        forms = lambda night: {swimmers.SCHOOLS[n]['form'] for n in swimmers.active(LAKE, night)}
        self.assertIn('goldeen', forms(False))
        self.assertNotIn('goldeen', forms(True))
        self.assertIn('staryu', forms(True))
        self.assertNotIn('staryu', forms(False))
        self.assertGreaterEqual(len(forms(False)), 5)
        self.assertEqual([], swimmers.active(Z('tide_town'), False))

    def test_casting_beside_a_school_favours_it_and_keeps_the_odds(self):
        near = swimmers.near(LAKE, 12, 27, False)
        self.assertEqual([('common', 'poliwag')], near)
        self.assertEqual([], swimmers.near(LAKE, 33, 28, False))
        rng = Random(5)
        rows = [outcome(rng, False, False, False, 'starfall_lake', near) for _ in range(12000)]
        tiers = Counter(r[0] for r in rows)
        for tier, rate in zip(fishing.TIERS, (.6, .3, .08, .02)):
            self.assertAlmostEqual(rate, tiers[tier]/12000, delta=.015)
        common = Counter(r[1] for r in rows if r[0] == 'common')
        self.assertEqual({'poliwag', 'psyduck'}, set(common))
        self.assertAlmostEqual(.7, common['poliwag']/sum(common.values()), delta=.03)
        self.assertEqual({'totodile'}, {r[1] for r in rows if r[0] == 'rare'})


if __name__ == '__main__':
    unittest.main()
