"""Tests of tools/check_creatures.py: python3 -m unittest discover -s tools/tests"""
import copy
import json
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tools'))
import check_creatures as checker  # noqa: E402

EXAMPLE = checker.read(checker.EXAMPLE)
GAME = checker.Game(skip=[checker.EXAMPLE])


class Messages(unittest.TestCase):
    def problems(self, change):
        pack = copy.deepcopy(EXAMPLE)
        change(pack)
        return '\n'.join(checker.check(pack, GAME))

    def test_the_example_is_fine(self):
        self.assertEqual('', self.problems(lambda pack: None))

    def test_the_example_stays_reserved(self):
        # The tests load it together with the real packs, so no creature may use its number or ids.
        pack = json.loads(json.dumps(EXAMPLE).replace('mossling', 'fernpuff'))
        found = checker.check(pack, checker.Game())
        self.assertEqual(1, len(found), found)
        self.assertIn('number 9601 belongs to mossling', found[0])

    def test_a_wrong_json_type_is_explained(self):
        def nested(pack):
            pack['creatures']['mossling']['evolution'] = []
        for change in (lambda p: p.update(identity=[]), lambda p: p.update(text=[]), nested,
                       lambda p: p.update(forms={}), lambda p: p.update(moves={'a': 1}),
                       lambda p: p['identity'].update(identities={'a': {'rules': [{}]}})):
            self.assertIn(' must be a', self.problems(change))
        self.assertTrue(checker.check([], GAME))

    def test_each_mistake_is_named(self):
        def drop(section, *path):
            def change(pack):
                target = pack[section]
                for key in path[:-1]:
                    target = target[key]
                del target[path[-1]]
            return change

        def put(section, *path, value):
            def change(pack):
                target = pack[section]
                for key in path[:-1]:
                    target = target[key]
                target[path[-1]] = value
            return change

        cases = {
            'section "loadouts" is missing': lambda p: p.pop('loadouts'),
            'section "moove" is unknown': lambda p: p.update(moove={}),
            'already taken': put('forms', 0, 'id', value='pikachu'),
            'belongs to pikachu': put('forms', 0, 'dex', value=25),
            'above 9000': put('forms', 0, 'dex', value=1200),
            'type is "moss"': put('forms', 0, 'type', value='moss'),
            'max_stage must be 1': put('forms', 0, 'max_stage', value=2),
            'max_hp is 999': put('creatures', 'mossling', 'max_hp', value=999),
            'no entry in "loadouts"': drop('loadouts', 'mossling'),
            '"mossling_nudge" does not exist': drop('moves', 'mossling_nudge'),
            'kind is "laser"': put('moves', 'mossling_nudge', 'kind', value='laser'),
            'power must be a number': drop('moves', 'mossling_nudge', 'power'),
            'vfx_profile "none" does not exist': put('moves', 'mossling_nudge', 'vfx_profile', value='none'),
            'ultimate_profiles is "None"': drop('ultimate_profiles', 'mossling_moss_ring'),
            'stance is "lazy"': put('identity', 'forms', 'mossling', 'stance', value='lazy'),
            'Chinese text "move.mossling_nudge" is missing': drop('text', 'zh_CN', 'move.mossling_nudge'),
            'exactly one egg_tiers group': lambda p: p.pop('egg_tiers'),
            'at least one of its two moves': lambda p: [
                p['moves'][m].update(kind='status', status='haste', duration=1)
                for m in ('mossling_leaf_toss', 'mossling_nudge')],
            'its kind must be "signature"': put('moves', 'mossling_moss_ring', 'kind', value='melee'),
            'status is "sleepy"': put('moves', 'mossling_soft_bed', 'status', value='sleepy'),
            'duration must be a number': drop('moves', 'mossling_soft_bed', 'duration'),
            'dash_speed must be a number': put('moves', 'mossling_nudge', 'kind', value='dash'),
            'power is 99999': put('moves', 'mossling_nudge', 'power', value=99999),
            'mossling_nudge: power must be': put('moves', 'mossling_nudge', 'power', value=float('nan')),
            'egg_tiers is "comon"': lambda p: p.update(egg_tiers={'comon': ['mossling']}),
            '"mosling" is not in "creatures"': put('pve_pools', 'common', value=['mosling']),
            'must stay empty': lambda p: p.update(default_unlocks=['mossling']),
            'trigger "on" is "sneeze"': put('identity', 'identities', value={'a': {'rules': [
                {'trigger': {'on': 'sneeze'}, 'effects': [{'do': 'dance'}]}]}}),
            'sources.sprites': drop('sources', 'sprites'),
        }
        for expected, change in cases.items():
            with self.subTest(expected):
                self.assertIn(expected, self.problems(change))


if __name__ == '__main__':
    unittest.main()
