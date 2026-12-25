"""Growth rules: level cap by badges, evolution requirements by family, growth of attributes past
level 10, tiers of legends, and display names.
"""
import unittest
from unittest.mock import patch

from activities.life import HOUR
from battle.encounter import capped, curve, member, reward
from creatures import display_names, field_data, growth
from creatures.field_data import FORMS, LINES, unit
from creatures.growth import (
    CAP_BY_BADGES, MAX_LEVEL, legend_level, level_cap, requirements, stat_multiplier,
)
from field.wild import Field
from world.places import SPOTS

WILD = dict(key='mareep', rank=1, level=10)


def field():
    return Field([dict(partner=0), dict(partner=1)], False, seed=1)


def win_badges(f, i, *keys):
    for k in keys:
        f.seen[i][k] = '胜利'


def grind(mon, cap, foe=WILD, times=60):
    for _ in range(times):
        mon = reward(mon, foe, LINES[mon['key']], cap)
    return mon


class Cap(unittest.TestCase):
    def test_cap_per_badge_band(self):
        # 10 with 0 or 1 badges, then 13/16/18/20/23/26/29, and 30 after the final four.
        self.assertEqual([10, 10, 13, 16, 18, 20, 23, 26, 29], [level_cap(n) for n in range(9)])
        self.assertEqual(29, level_cap(12))
        self.assertEqual(30, level_cap(8, champion=True))
        for bad in (-1, None, '2', 1.5):
            self.assertEqual(10, level_cap(bad))
        self.assertEqual(MAX_LEVEL, CAP_BY_BADGES[1])
        self.assertGreaterEqual(len(curve('charmander')), growth.LEVEL_LIMIT)

    def test_badges_come_from_gym_wins(self):
        f = field()
        self.assertEqual({'tide': '浪花徽章', 'wind': '风铃徽章', 'maple': '枫叶徽章',
                          'sandstone': '沙岩徽章', 'deepwood': '深林徽章', 'fog_gym': '雾港徽章',
                          'canyon_gym': '峡谷徽章'},
                         {k: s['badge'] for k, s in SPOTS.items() if s.get('badge')})
        self.assertEqual((0, 10), (f.badge_count(0), f.level_cap(0)))
        win_badges(f, 0, 'tide')
        self.assertEqual((1, 10), (f.badge_count(0), f.level_cap(0)))
        win_badges(f, 0, 'wind')
        self.assertEqual((2, 13), (f.badge_count(0), f.level_cap(0)))
        # Elites and bosses are not badges, and badges count per trainer.
        win_badges(f, 0, 'bay', 'elite9')
        self.assertEqual(2, f.badge_count(0))
        self.assertEqual(10, f.level_cap(1))

    def test_first_hour_cap_unchanged(self):
        top = grind(member('charmander', 1, 9), level_cap(1))
        self.assertEqual(10, top['level'])
        self.assertEqual(curve('charmander')[9], top['xp'])
        self.assertIsNone(top['next'])
        self.assertEqual('charizard', top['form'])

    def test_higher_cap_one_level_per_win(self):
        mon = dict(member('charmander', 10, 9), form='charizard')
        foe = dict(WILD, level=12)
        levels = [mon['level']]
        for _ in range(80):
            mon = reward(mon, foe, LINES['charmander'], 13)
            levels.append(mon['level'])
        self.assertEqual(13, levels[-1])
        self.assertIsNone(mon['next'])
        self.assertTrue(all(b-a in (0, 1) for a, b in zip(levels, levels[1:])))
        self.assertEqual([10, 11, 12, 13], sorted(set(levels)))

    def test_over_cap_partner_keeps_its_xp(self):
        # A legend that joined at level 14 gains nothing under a cap of 13, and loses no level
        # either.
        legend = dict(member('mew', 14, 0), form='mew')
        after = reward(legend, WILD, LINES['mew'], 13)
        self.assertEqual((14, legend['xp']), (after['level'], after['xp']))

    def test_field_growth_uses_cap(self):
        f = field()
        f.books[0][0] = dict(member(f.books[0][0]['key'], 10, 9),
                             form=LINES[f.books[0][0]['key']][-1])
        f.grow(0, 0, dict(WILD, level=12))
        self.assertEqual(10, f.books[0][0]['level'])
        win_badges(f, 0, 'tide', 'wind')
        for _ in range(80):
            f.grow(0, 0, dict(WILD, level=12))
        self.assertEqual(13, f.books[0][0]['level'])

    def test_badge_refreshes_next(self):
        f = field()
        f.add_mon(0, member('zubat', 10, 2))
        self.assertIsNone(f.books[0][-1]['next'])
        win_badges(f, 0, 'tide', 'wind')
        f.refresh_caps(0)
        self.assertEqual(curve('zubat')[10], f.books[0][-1]['next'])
        self.assertEqual(f.books[0][-1], capped(f.books[0][-1], 13))


class Thresholds(unittest.TestCase):
    def test_existing_families_keep_5_10(self):
        # Families of chapters one and two (including the reused Pidgey and Oddish) have their own
        # requirements in progression.json, and so do the species borrowed by chapters three to
        # five (Hoppip, Bellsprout, Slowpoke, Sandshrew, Electabuzz...). Every other family uses
        # 5/10.
        from creatures.field_data import (CHAPTER1_SPECIES, CHAPTER2_SPECIES, CHAPTER3_EVOLUTION,
                                          CHAPTER4_EVOLUTION, CHAPTER5_EVOLUTION)
        for key in LINES:
            if (key in CHAPTER1_SPECIES or key in CHAPTER2_SPECIES or key in CHAPTER3_EVOLUTION
                    or key in CHAPTER4_EVOLUTION or key in CHAPTER5_EVOLUTION):
                continue
            self.assertEqual((5, 10), requirements(key), key)
        self.assertEqual((11,), requirements('hollowbadger'))
        self.assertEqual((12,), requirements('crimsonhart'))
        self.assertEqual({'alleyhound': (13,), 'steamsnail': (13,), 'pidgey': (12, 18),
                          'oddish': (12, 18), 'diglett': (14,), 'magnemite': (14,),
                          'venonat': (13,)},
                         {k: requirements(k) for k in CHAPTER2_SPECIES
                          if k in growth.FAMILY_REQUIREMENTS})
        mon = member('charmander', 4, 9)
        mon = reward(mon, dict(WILD, level=6), LINES['charmander'], 10)
        self.assertEqual((5, 'charmeleon'), (mon['level'], mon['form']))

    def test_configured_family_uses_own_thresholds(self):
        with patch.dict(growth.FAMILY_REQUIREMENTS, {'charmander': (14, 26)}):
            self.assertEqual((14, 26), requirements('charmander'))
            mon = grind(member('charmander', 1, 9), 13, dict(WILD, level=12))
            self.assertEqual((13, 'charmander'), (mon['level'], mon['form']))
            mon = grind(mon, 16, dict(WILD, level=15))
            self.assertEqual((16, 'charmeleon'), (mon['level'], mon['form']))
            mon = grind(mon, 30, dict(WILD, level=30), times=200)
            self.assertEqual((30, 'charizard'), (mon['level'], mon['form']))
        # Other families are not affected.
        self.assertEqual((5, 10), requirements('squirtle'))
        self.assertEqual((5, 10), requirements('charmander'))


class Stats(unittest.TestCase):
    def test_unchanged_up_to_ten(self):
        for level in range(1, 11):
            self.assertAlmostEqual(1+(level-1)*.02, stat_multiplier(level), places=9)

    def test_growth_beyond_ten(self):
        self.assertAlmostEqual(1.195, stat_multiplier(11))
        self.assertAlmostEqual(1.255, stat_multiplier(15))
        self.assertAlmostEqual(1.33, stat_multiplier(20))
        self.assertAlmostEqual(1.48, stat_multiplier(30))
        self.assertAlmostEqual(1.48, stat_multiplier(45))
        levels = [stat_multiplier(n) for n in range(1, 31)]
        self.assertEqual(levels, sorted(levels))

    def test_unit_carries_multiplier(self):
        self.assertAlmostEqual(1.18, unit(member('pichu', 10, 9))['mult'])
        self.assertAlmostEqual(1.33, unit(member('pichu', 20, 9))['mult'])


class Legends(unittest.TestCase):
    def test_tiers(self):
        for key in ('raikou', 'entei', 'suicune', 'mew', 'ho-oh'):
            for badges in (0, 1):
                self.assertEqual(10, legend_level(key, 10, badges), key)
        self.assertEqual(14, legend_level('mew', 10, 2))
        # Ho-Oh is level 13 with two badges (measured: at 14 a solo player only wins 33%).
        self.assertEqual(13, legend_level('ho-oh', 10, 5))
        self.assertEqual(10, legend_level('raikou', 10, 8))
        self.assertEqual(10, legend_level('mew', 10, None))

    def test_field_uses_host_badges(self):
        f = field()
        mew = SPOTS['mew']
        self.assertEqual(10, f.spot_level(0, mew))
        win_badges(f, 0, 'tide')
        self.assertEqual(10, f.spot_level(0, mew))
        win_badges(f, 0, 'wind')
        self.assertEqual(14, f.spot_level(0, mew))
        self.assertEqual(10, f.spot_level(1, mew))
        self.assertEqual(10, f.spot_level(0, SPOTS['suicune']))
        self.assertEqual(9, f.spot_level(0, SPOTS['wind']))
        # A legend in battle uses the tier of whoever started it.
        f.begin_trial(0, 'mew', False)
        self.assertEqual(14, f.fights[0].foe['level'])
        self.assertEqual(10, SPOTS['mew']['level'])
        f.fights[0].game.close()

    def test_spots_list_shows_tier_level(self):
        f = field()
        win_badges(f, 0, 'tide', 'wind')
        f.flags['school'] = 'x'
        f.now = 0
        f.life.offset = 22*HOUR  # Mew only appears at night
        f.players[0].update(region=SPOTS['mew']['z'])
        spots = {s['id']: s for s in f.spots_for(0, SPOTS['mew']['z'])}
        self.assertEqual(14, spots['mew']['level'])
        self.assertEqual(10, {s['id']: s
                              for s in f.spots_for(1, SPOTS['mew']['z'])}['mew']['level'])


class DisplayNames(unittest.TestCase):
    def test_overrides_only_rename(self):
        forms = {'pichu': '皮丘', 'eevee': '伊布'}
        self.assertEqual(['pichu'], display_names.apply(forms, {'pichu': '电团团', 'nobody': '谁'}))
        self.assertEqual({'pichu': '电团团', 'eevee': '伊布'}, forms)
        self.assertEqual('电团团', display_names.display_name(forms, 'pichu'))
        self.assertEqual('nobody', display_names.display_name(forms, 'nobody'))

    def test_shipped_overrides_are_valid(self):
        for key, name in display_names.load().items():
            self.assertIn(key, FORMS)
            self.assertTrue(name)

    def test_rename_does_not_touch_saves_or_battle(self):
        mon = member('pichu', 3, 9)
        battle = unit(mon)
        f = field()
        f.add_mon(0, member('pichu', 3, 9))
        book = [dict(b) for b in f.books[0]]
        with patch.dict(field_data.FORMS, {'pichu': '电团团'}):
            self.assertEqual('电团团', field_data.display_name('pichu'))
            self.assertEqual(battle, unit(member('pichu', 3, 9)))
            self.assertEqual(book, f.books[0])
            f.add_mon(0, member('pichu', 3, 9))
            self.assertEqual('pichu', f.books[0][-1]['key'])
            self.assertIn('电团团', f.log[0][-1])
        self.assertEqual('皮丘', field_data.display_name('pichu'))


if __name__ == '__main__':
    unittest.main()
