"""Species of chapter two: art of the original ones is complete and names are unique; original and
reused ones can spawn and be caught, and evolutions, requirements and temperaments are
registered.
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
from creatures.field_data import (CHAPTER1_POOLS, CHAPTER2_SPECIES, CHAPTER2_POOLS,
                                  CHAPTER2_EVOLUTION, CHAPTER2_EVOLVED, CHAPTER2_TEMPER,
                                  CHAPTER2_ORIGINAL, CHAPTER2_REUSED, FAMILY, FORMS, LINES, CATALOG,
                                  POOLS, WEIGHTS)
from transport.resources import FILES, sprites
from activities.skills import able
from creatures.temperament import temper, TEMPERAMENTS
from field.catalog import WORLD
from field.wild import Field
from world.regions import HOME, TOWN
from test_chapter1_species import ANIMS, one_off

ROOT = Path(__file__).resolve().parents[2]
PACK = json.loads((ROOT / 'data/chapter2/creatures.json').read_text())
I18N = json.loads((ROOT / 'data/i18n/chapter2.json').read_text())
NEW_FORMS = [f['id'] for f in PACK['forms']]
EVOLVED = CHAPTER2_EVOLVED
# Requirements of reused forms (evolution.families in progression.json). Murkrow does not evolve
# and has no entry.
GATES = {'alleyhound': (13,), 'steamsnail': (13,), 'pidgey': (12, 18), 'oddish': (12, 18),
         'diglett': (14,), 'magnemite': (14,), 'venonat': (13,)}


def other_forms():
    """Every form in the repository outside chapter two (keys, Chinese and English names),
    including chapter one.
    """
    forms = list(json.loads((ROOT / 'data/roster_001_151.json').read_text())['forms'])
    for path in json.loads((ROOT / 'data/roster_expansions.json').read_text())['packs']:
        if '/chapter2/' not in path:
            forms += json.loads((ROOT / path.removeprefix('res://')).read_text()).get('forms', [])
    return forms


class AssetTest(unittest.TestCase):
    def test_eight_forms(self):
        self.assertEqual(8, len(NEW_FORMS))
        self.assertEqual(set(CHAPTER2_ORIGINAL), {f['family_id'] for f in PACK['forms']})
        self.assertEqual(set(NEW_FORMS) - set(CHAPTER2_ORIGINAL), set(EVOLVED.values()))
        self.assertIn('res://data/chapter2/creatures.json',
                      json.loads((ROOT / 'data/roster_expansions.json').read_text())['packs'])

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
        self.assertEqual([f['dex'] for f in PACK['forms']], list(range(9101, 9109)))

    def test_display_names(self):
        for key in CHAPTER2_ORIGINAL:
            self.assertEqual(FORMS[key], CHAPTER2_SPECIES[key][0])
        self.assertEqual(FORMS['lanewarden'], '护巷犬')
        self.assertEqual(FORMS['locoshell'], '机车螺')

    def test_text_is_warm(self):
        text = json.dumps([PACK, I18N], ensure_ascii=False)
        for word in ('实验', '联盟', '失踪'):
            self.assertNotIn(word, text)
        for lang in ('en', 'zh_CN'):
            for mid in PACK['moves']:
                self.assertTrue(mid.startswith('ch2_'))
                self.assertIn('move.' + mid, I18N[lang])
                self.assertIn('move.%s.desc' % mid, I18N[lang])


class FieldTest(unittest.TestCase):
    def setUp(self):
        self.field = Field([dict(partner=0), dict(partner=1)], False, seed=11)

    def force(self, key, level=None):
        """Spawn one species of chapter two with the rank and level band from
        field_data.CHAPTER2_SPECIES (as spawn_chapter1 does).
        """
        _, rank, (low, high), *_ = CHAPTER2_SPECIES[key]
        m = self.field.spawn(TOWN, [HOME[0] + 20, HOME[1] + 24], key)
        m.update(rank=rank, level=level if level is not None else self.field.rng.randint(low, high))
        return m

    def test_spawn_rank_and_level_band(self):
        # This test looks at partners spawned by force near the town centre, so take the view from
        # there.
        self.field.players[0]['pos'] = HOME.copy()
        for key, (_, rank, (low, high), *_rest) in CHAPTER2_SPECIES.items():
            m = self.force(key)
            self.assertEqual((m['key'], m['rank']), (key, rank))
            self.assertTrue(low <= m['level'] <= high)
            self.assertIn(m['id'], self.field.local[TOWN])
            view = [w for w in self.field.view(0)['wild'] if w[0] == m['id']]
            self.assertEqual(len(view), 1)

    def test_pools_are_separate_and_resolvable(self):
        for zone, pool in CHAPTER2_POOLS.items():
            self.assertEqual(len(pool), len(WEIGHTS), zone)
            self.assertEqual(7, len(pool), zone)
        self.assertEqual(list(CHAPTER2_POOLS.values()), POOLS[15:17])
        self.assertEqual(set().union(*CHAPTER2_POOLS.values()), set(CHAPTER2_SPECIES))
        # The reused forms never appeared in the 12 home zones or the three of chapter one.
        self.assertFalse(set().union(*POOLS[:12]) & set(CHAPTER2_REUSED))
        self.assertFalse(set().union(*CHAPTER1_POOLS.values()) & set(CHAPTER2_REUSED))

    def test_catch_into_party(self):
        f = self.field
        m = self.force('platcat', level=9)
        f.books[0][0]['level'] = 13
        f.players[0]['pos'] = [m['pos'][0] - 30, m['pos'][1]]
        self.assertGreater(f.chance(0, m), 0)
        with patch.object(f.rng, 'randrange', return_value=0):
            f.act(0, 'throw', m['id'])
        self.assertEqual(f.events[0][1], 'caught')
        self.assertEqual([b['key'] for b in f.books[0]][-1], 'platcat')
        self.assertNotIn(m['id'], f.wild)
        f.act(0, 'lead', 1)
        self.assertEqual(f.players[0]['lead'], 'platcat')
        self.assertIn('platcat', json.dumps(f.view(0)['book']))

    def test_rare_tier_needs_a_battle(self):
        m = self.force('clockowl')
        self.field.books[0][0]['level'] = 16
        self.field.players[0]['pos'] = [m['pos'][0] - 30, m['pos'][1]]
        self.assertEqual(self.field.capture(0, m).reason, '稀有')

    def test_battle_unit_and_challenge(self):
        f = self.field
        m = self.force('alleyhound', level=10)
        f.players[0]['pos'] = [m['pos'][0] - 30, m['pos'][1]]
        f.act(0, 'challenge', m['id'])
        fight = f.fights[0]
        self.assertIsNotNone(fight)
        self.assertEqual(fight.game.spec['picks'][1], ['alleyhound'])
        self.assertEqual(fight.game.spec['field'][1]['stage'], 1)
        fight.game.close()


class LineTest(unittest.TestCase):
    def test_evolution_lines(self):
        for key in CHAPTER2_ORIGINAL:
            self.assertEqual(FAMILY[key], key)
            self.assertEqual(LINES[key], [key] + ([EVOLVED[key]] if key in EVOLVED else []))
        for key in CHAPTER2_SPECIES:
            for form in LINES[key]:
                self.assertIn(form, CATALOG)
        self.assertEqual(CHAPTER2_EVOLUTION, GATES)
        for key in CHAPTER2_SPECIES:
            if len(LINES[key]) > 1:
                self.assertIn(key, CHAPTER2_EVOLUTION, key)
        for key, gates in CHAPTER2_EVOLUTION.items():
            self.assertEqual(len(gates), len(LINES[key]) - 1, key)
            low, high = CHAPTER2_SPECIES[key][2]
            self.assertGreater(gates[0], high - 1, key)

    def test_evolves_through_field_growth(self):
        # Alleyhound evolves at 13: not at the cap of 10, but once the cap is raised to 13 (2
        # badges).
        mon = member('alleyhound', 10, TOWN)
        held = reward(mon, dict(key='platcat', level=10, rank=0), LINES['alleyhound'])
        self.assertEqual(held['form'], 'alleyhound')
        after = member('alleyhound', 10, TOWN)
        while after['level'] < 13:
            after = reward(after, dict(key='platcat', level=12, rank=6), LINES['alleyhound'], 13)
            if after['level'] < 13:
                self.assertEqual(after['form'], 'alleyhound')
        self.assertEqual(after['form'], 'lanewarden')
        self.assertEqual(field_data.unit(after)['stage'], 2)
        self.assertEqual(CATALOG['lanewarden'][6], 'fighting')

    def test_battle_catalog_kits(self):
        for form in NEW_FORMS:
            kind, moves, ult, hp, atk, df, second = CATALOG[form]
            self.assertEqual(len(moves), 2, form)
            # The ultimate is only available in the final form (as in field_catalog.gd).
            self.assertEqual(bool(ult), form not in EVOLVED, form)
            self.assertTrue(150 <= hp <= 300 and 10 <= atk <= 20, form)


class TemperTest(unittest.TestCase):
    def test_temper_entries(self):
        self.assertEqual(set(CHAPTER2_TEMPER), set(CHAPTER2_SPECIES))
        for key, kind in CHAPTER2_TEMPER.items():
            self.assertIn(kind, TEMPERAMENTS)
            self.assertEqual(temper(key), kind)
        aggressive = [k for k, v in CHAPTER2_TEMPER.items() if v == 'aggressive']
        self.assertEqual(sorted(aggressive), ['alleyhound', 'tinbeetle'])

    def test_field_skills(self):
        self.assertTrue(able('alleyhound', 'cut'))
        self.assertTrue(able('lanewarden', 'strength'))
        self.assertTrue(able('locoshell', 'strength'))
        self.assertTrue(able('diglett', 'smash'))
        self.assertFalse(able('platcat', 'smash'))


if __name__ == '__main__':
    unittest.main()
