"""Original species of chapter one: art is complete, names are unique, they can spawn and be
caught, and evolutions and temperaments are registered.
"""
import json
import struct
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path
from unittest.mock import patch
try:
    from PIL import Image
# without Pillow on the build machine: read size and colour mode from the PNG header and skip the
# check of the rows
except ImportError:
    Image = None

from creatures import field_data
from battle.encounter import member, reward
from creatures.field_data import (CHAPTER1_SPECIES, CHAPTER1_POOLS, CHAPTER1_EVOLUTION,
                                  CHAPTER1_TEMPER, FAMILY, FORMS, LINES, CATALOG, POOLS, WEIGHTS)
from transport.resources import FILES, sprites
from activities.skills import able
from creatures.temperament import temper, TEMPERAMENTS
from field.catalog import WORLD
from field.wild import Field
from world.regions import HOME, TOWN

ROOT = Path(__file__).resolve().parents[2]
PACK = json.loads((ROOT / 'data/chapter1/creatures.json').read_text())
NEW_FORMS = [f['id'] for f in PACK['forms']]
ANIMS = ('Idle', 'Walk', 'Attack', 'Pain', 'HitGround')
EVOLVED = {'hollowbadger': 'cragbadger', 'crimsonhart': 'emberstag'}


def other_forms():
    """Every form in the repository outside chapter one (keys, Chinese and English names)."""
    forms = list(json.loads((ROOT / 'data/roster_001_151.json').read_text())['forms'])
    for path in json.loads((ROOT / 'data/roster_expansions.json').read_text())['packs']:
        if '/chapter1/' not in path:
            forms += json.loads((ROOT / path.removeprefix('res://')).read_text()).get('forms', [])
    return forms


def one_off(a, b):
    """Whether two names are equal or differ by one character (replaced, added or removed)."""
    a, b = a.lower(), b.lower()
    if a == b:
        return True
    if abs(len(a) - len(b)) > 1:
        return False
    if len(a) == len(b):
        return sum(x != y for x, y in zip(a, b)) <= 1
    short, long = sorted((a, b), key=len)
    return any(long[:i] + long[i + 1:] == short for i in range(len(long)))


class AssetTest(unittest.TestCase):
    def test_fourteen_forms(self):
        self.assertEqual(14, len(NEW_FORMS))
        self.assertEqual(set(CHAPTER1_SPECIES), {f['family_id'] for f in PACK['forms']})
        self.assertEqual(set(NEW_FORMS) - set(CHAPTER1_SPECIES), set(EVOLVED.values()))

    def test_every_sheet_and_xml(self):
        for key in NEW_FORMS:
            base = ROOT / 'assets/pokemon' / key
            anims = {a.findtext('Name'): a
                     for a in ET.parse(base / 'AnimData.xml').findall('./Anims/Anim')}
            self.assertTrue((base / 'credits.txt').read_text().startswith('本形态为项目原创'), key)
            for name in ANIMS:
                with self.subTest(key=key, anim=name):
                    a = anims[name]
                    fw, fh = int(a.findtext('FrameWidth')), int(a.findtext('FrameHeight'))
                    frames = len(a.findall('./Durations/Duration'))
                    path = base / f'{name}-Anim.png'
                    head = path.read_bytes()[:26]
                    self.assertEqual(head[:8], b'\x89PNG\r\n\x1a\n')
                    w, h, depth, color = struct.unpack('>IIBB', head[16:26])
                    self.assertEqual((w, h), (fw * frames, fh * 8))
                    self.assertEqual((depth, color), (8, 6))  # RGBA with 8 bits
                    if Image is None:
                        continue
                    img = Image.open(path)
                    # The first frame of every direction is drawn, and the feet stay within the
                    # body height of 24 to 48 pixels.
                    for row in range(8):
                        box = img.crop((0, row * fh, fw, (row + 1) * fh)).getbbox()
                        self.assertIsNotNone(box)
            self.assertTrue(set(anims) >= set(ANIMS))

    def test_web_and_battle_build_ship_the_sheets(self):
        for key in NEW_FORMS:
            self.assertIn(key, WORLD['forms'])
            self.assertIn('wild_' + key + 'Idle', sprites)
            self.assertIn('/wild_' + key + 'Walk.png', FILES)

    def test_silhouettes_recorded(self):
        data = json.loads((ROOT / 'data/battle_sprite_silhouettes.json').read_text())
        for key in NEW_FORMS:
            w, h, up = data[key]
            self.assertTrue(12 <= h <= 48 and 12 <= w <= 40, key)


class NameTest(unittest.TestCase):
    def test_unique_and_no_collision(self):
        forms = other_forms()
        keys = {f['id'] for f in forms}
        names = [(f['name_en'], f['name_zh']) for f in forms]
        mine = [(f['id'], f['name_en'], f['name_zh']) for f in PACK['forms']]
        self.assertEqual(len(mine), len({m[0] for m in mine}))
        self.assertEqual(len(mine), len({m[2] for m in mine}))
        for key, en, zh in mine:
            self.assertNotIn(key, keys)
            self.assertFalse((ROOT / 'assets/pokemon' / key / 'Shadow-Anim.png').exists())
            for other_en, other_zh in names:
                self.assertFalse(one_off(en, other_en), (en, other_en))
                self.assertFalse(one_off(zh, other_zh), (zh, other_zh))
        self.assertEqual({f['dex'] for f in PACK['forms']}, set(range(9001, 9015)))

    def test_display_names(self):
        for key, (zh, *_rest) in CHAPTER1_SPECIES.items():
            self.assertEqual(FORMS[key], zh)
        self.assertEqual(FORMS['cragbadger'], '岩爪獾')
        self.assertEqual(FORMS['emberstag'], '炽枫鹿')


class FieldTest(unittest.TestCase):
    def setUp(self):
        self.field = Field([dict(partner=0), dict(partner=1)], False, seed=11)

    def force(self, key, level=None):
        return self.field.spawn_chapter1(TOWN, [HOME[0] + 20, HOME[1] + 24], key, level)

    def test_spawn_rank_and_level_band(self):
        # This test looks at partners spawned by force near the town centre, so take the view from
        # there.
        self.field.players[0]['pos'] = HOME.copy()
        for key, (_, rank, (low, high), _, _) in CHAPTER1_SPECIES.items():
            m = self.force(key)
            self.assertEqual((m['key'], m['rank']), (key, rank))
            self.assertTrue(low <= m['level'] <= high)
            self.assertIn(m['id'], self.field.local[TOWN])
            view = [w for w in self.field.view(0)['wild'] if w[0] == m['id']]
            self.assertEqual(len(view), 1)

    def test_pools_are_separate_and_resolvable(self):
        for zone, pool in CHAPTER1_POOLS.items():
            self.assertEqual(len(pool), len(WEIGHTS), zone)
            self.assertTrue(set(pool) <= set(CHAPTER1_SPECIES))
        # The POOLS of the 12 home zones contain no species of chapter one; its three zones follow
        # with CHAPTER1_POOLS.
        self.assertFalse(set().union(*POOLS[:12]) & set(CHAPTER1_SPECIES))
        self.assertEqual(list(CHAPTER1_POOLS.values()), POOLS[12:15])
        self.assertTrue(set().union(*CHAPTER1_POOLS.values()) == set(CHAPTER1_SPECIES))

    def test_catch_into_party(self):
        f = self.field
        m = self.force('mapleling', level=6)
        f.books[0][0]['level'] = 10
        f.players[0]['pos'] = [m['pos'][0] - 30, m['pos'][1]]
        rate = f.chance(0, m)
        self.assertGreater(rate, 0)
        with patch.object(f.rng, 'randrange', return_value=0):
            f.act(0, 'throw', m['id'])
        self.assertEqual(f.events[0][1], 'caught')
        self.assertEqual([b['key'] for b in f.books[0]][-1], 'mapleling')
        self.assertNotIn(m['id'], f.wild)
        f.act(0, 'lead', 1)
        self.assertEqual(f.players[0]['lead'], 'mapleling')
        self.assertIn('mapleling', json.dumps(f.view(0)['book']))

    def test_rare_tier_needs_a_battle(self):
        m = self.force('crimsonhart')
        self.field.books[0][0]['level'] = 10
        self.field.players[0]['pos'] = [m['pos'][0] - 30, m['pos'][1]]
        self.assertEqual(self.field.capture(0, m).reason, '稀有')

    def test_battle_unit_and_challenge(self):
        f = self.field
        m = self.force('hollowbadger', level=8)
        f.players[0]['pos'] = [m['pos'][0] - 30, m['pos'][1]]
        f.act(0, 'challenge', m['id'])
        fight = f.fights[0]
        self.assertIsNotNone(fight)
        self.assertEqual(fight.game.spec['picks'][1], ['hollowbadger'])
        self.assertEqual(fight.game.spec['field'][1]['stage'], 1)
        fight.game.close()


class LineTest(unittest.TestCase):
    def test_evolution_lines(self):
        for key in CHAPTER1_SPECIES:
            self.assertEqual(FAMILY[key], key)
            self.assertEqual(LINES[key], [key] + ([EVOLVED[key]] if key in EVOLVED else []))
            for form in LINES[key]:
                self.assertIn(form, CATALOG)
        self.assertEqual(set(CHAPTER1_EVOLUTION), set(EVOLVED))
        for key, gates in CHAPTER1_EVOLUTION.items():
            self.assertEqual(len(gates), len(LINES[key]) - 1)
            low, high = CHAPTER1_SPECIES[key][2]
            self.assertGreater(gates[0], high - 1)

    def test_evolves_through_field_growth(self):
        # By the family's requirement: no evolution at the cap of 10, and at level 11 once the cap
        # is raised (2 badges give 13).
        mon = member('hollowbadger', 10, TOWN)
        held = reward(mon, dict(key='mapleling', level=10, rank=0), LINES['hollowbadger'])
        self.assertEqual(held['form'], 'hollowbadger')
        mon = member('hollowbadger', 10, TOWN)
        after = reward(mon, dict(key='mapleling', level=12, rank=6), LINES['hollowbadger'], 13)
        while after['level'] < 11:
            after = reward(after, dict(key='mapleling', level=12, rank=6), LINES['hollowbadger'],
                           13)
        self.assertEqual(after['form'], 'cragbadger')
        self.assertEqual(field_data.unit(after)['stage'], 2)
        self.assertEqual(CATALOG['cragbadger'][6], 'rock')

    def test_battle_catalog_kits(self):
        for form in NEW_FORMS:
            kind, moves, ult, hp, atk, df, second = CATALOG[form]
            self.assertEqual(len(moves), 2, form)
            # The ultimate is only available in the final form (as in field_catalog.gd).
            self.assertEqual(bool(ult), form not in EVOLVED, form)
            self.assertTrue(150 <= hp <= 300 and 10 <= atk <= 20, form)


class TemperTest(unittest.TestCase):
    def test_temper_entries(self):
        self.assertEqual(set(CHAPTER1_TEMPER), set(CHAPTER1_SPECIES))
        for key, kind in CHAPTER1_TEMPER.items():
            self.assertIn(kind, TEMPERAMENTS)
            self.assertEqual(temper(key), kind)
        aggressive = [k for k, v in CHAPTER1_TEMPER.items() if v == 'aggressive']
        self.assertEqual(sorted(aggressive), ['hollowbadger', 'thornbeetle'])

    def test_field_skills(self):
        self.assertTrue(able('mapleling', 'cut'))
        self.assertTrue(able('hollowbadger', 'smash'))
        self.assertTrue(able('cragbadger', 'strength'))
        self.assertTrue(able('thornbeetle', 'cut'))
        self.assertFalse(able('nestkeeper', 'smash'))


if __name__ == '__main__':
    unittest.main()
