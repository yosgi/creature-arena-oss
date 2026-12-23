"""Tests of tools/check_creatures.py: python3 -m unittest discover -s tools/tests"""
import copy
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tools'))
import check_creatures as checker  # noqa: E402

EXAMPLE = checker.read(ROOT / 'docs/examples/community/mossling.json')
GAME = checker.Game()


class Messages(unittest.TestCase):
    def problems(self, change):
        pack = copy.deepcopy(EXAMPLE)
        change(pack)
        return '\n'.join(checker.check(pack, GAME))

    def test_the_example_is_fine(self):
        self.assertEqual('', self.problems(lambda pack: None))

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
            'sources.sprites': drop('sources', 'sprites'),
        }
        for expected, change in cases.items():
            with self.subTest(expected):
                self.assertIn(expected, self.problems(change))


if __name__ == '__main__':
    unittest.main()
