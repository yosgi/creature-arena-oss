"""Tests of tools/check_creatures.py: python3 -m unittest discover -s tools/tests"""
import copy
import contextlib
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tools'))
import check_creatures as checker  # noqa: E402

EXAMPLE = checker.read(checker.EXAMPLE)
GAME = checker.Game(skip=checker.EXAMPLE)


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

    def test_all_the_game_offers_may_be_used(self):
        def change(pack):
            pack['forms'][0]['secondary_type'] = 'flying'
            pack['moves']['mossling_nudge'].update(type='flying', vfx_profile='acid', sfx='hit_light')
            pack['loadouts']['mossling']['moves'][0] = 'canon_acid'
        self.assertEqual('', self.problems(change))

    def test_two_new_packs_are_compared(self):
        with tempfile.TemporaryDirectory() as folder:
            paths = []
            for name in ('fernpuff', 'budpuff'):
                text = json.dumps(EXAMPLE).replace('mossling', name).replace('9601', '9602')
                paths.append(Path(folder) / f'{name}.json')
                paths[-1].write_text(text)
            broken = Path(folder) / 'broken.json'
            broken.write_text('{')
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                self.assertEqual(1, checker.main([*paths, broken]))
        self.assertIn('number 9602 belongs to fernpuff', out.getvalue())
        self.assertIn('number 9602 belongs to budpuff', out.getvalue())
        self.assertIn('Not valid JSON', out.getvalue())

    def test_packs_with_the_same_mistake_do_not_approve_each_other(self):
        with tempfile.TemporaryDirectory() as folder:
            paths = []
            for number, name in enumerate(('fernpuff', 'budpuff', 'mudpuff'), 9602):
                pack = json.loads(json.dumps(EXAMPLE).replace('mossling', name).replace('9601', str(number)))
                pack['moves'][name + '_nudge'].update(kind='magic', power=99999)
                pack['pve_pools'] = {'secret': [name]}
                if name == 'mudpuff':
                    del pack['forms'][0]['id'], pack['forms'][0]['dex']
                    pack['moves'][name + '_nudge']['power'] = None
                paths.append(Path(folder) / f'{name}.json')
                paths[-1].write_text(json.dumps(pack))
            paths.append(Path(folder) / 'latin.json')
            paths[-1].write_bytes(b'{"a": "\xe9"}')
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                self.assertEqual(1, checker.main(paths))
        for text in ('fernpuff_nudge: kind is "magic"', 'budpuff_nudge: kind is "magic"',
                     'budpuff_nudge: power is 99999', 'A group in pve_pools is "secret"',
                     'mudpuff_nudge: power must be a number', 'saved as UTF-8'):
            self.assertIn(text, out.getvalue())

    def test_no_value_of_a_wrong_type_stops_the_check(self):
        def places(value, path=()):
            yield path
            for key in value if isinstance(value, dict) else range(len(value) if isinstance(value, list) else 0):
                yield from places(value[key], (*path, key))

        for path in places(EXAMPLE):
            for value in ([], {}, None, 7, 'x', [[]], {'a': []}):
                pack = copy.deepcopy(EXAMPLE)
                if path:
                    target = pack
                    for key in path[:-1]:
                        target = target[key]
                    target[path[-1]] = value
                else:
                    pack = value
                with self.subTest(path=path, value=value):
                    checker.check(pack, GAME)
                    if not checker.shape(pack):
                        checker.check_art(pack)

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
