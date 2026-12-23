"""Species of chapter four: half original (art complete, names unique), half borrowed from the
existing Pokedex; pools, level bands, temperaments and evolution requirements are registered.
Same structure as test_chapter3_species. The build machine has no Pillow or numpy, so they are
not imported at the top (test_deploy_deps).
"""
import json
import struct
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

# No Pillow on the build machine: read size and RGBA from the IHDR of the PNG. Only the check for
# empty rows needs Pillow.
try:
    from PIL import Image
except ImportError:
    Image = None

from creatures.field_data import (CHAPTER1_SPECIES, CHAPTER2_SPECIES, CHAPTER3_SPECIES,
                                  CHAPTER4_EVOLUTION, CHAPTER4_LEGEND, CHAPTER4_ORIGINAL,
                                  CHAPTER4_POOLS, CHAPTER4_SPECIES, CHAPTER3_LEGEND, FAMILY, FORMS,
                                  LINES, POOLS, WEIGHTS, START_STAGE)
from creatures.growth import FAMILY_REQUIREMENTS
from world.regions import Z
from transport.resources import FILES, sprites
from creatures.temperament import temper
from creatures.field_data import ROAMING_AGGRESSIVE as AGGRESSIVE
from field.catalog import WORLD
from field.population import calm_spot
from field.wild import Field

ANIMS = ('Idle', 'Walk', 'Attack', 'Pain', 'HitGround')


def one_off(a, b):
    """Whether two names are equal or differ by one character (replaced, added or removed). The
    same rule as in test_chapter1_species, copied here because that module imports Pillow at
    the top.
    """
    a, b = a.lower(), b.lower()
    if a == b:
        return True
    if abs(len(a) - len(b)) > 1:
        return False
    if len(a) == len(b):
        return sum(x != y for x, y in zip(a, b)) <= 1
    short, long = sorted((a, b), key=len)
    return any(long[:i] + long[i + 1:] == short for i in range(len(long)))


def png_header(path):
    """(width, height, bit depth, colour type); RGBA with 8 bits is (w, h, 8, 6)."""
    head = path.read_bytes()[:26]
    assert head[:8] == b'\x89PNG\r\n\x1a\n' and head[12:16] == b'IHDR', path
    return struct.unpack('>IIBB', head[16:26])


ROOT = Path(__file__).resolve().parents[2]
PACK = json.loads((ROOT / 'data/chapter4/creatures.json').read_text())
NEW_FORMS = [f['id'] for f in PACK['forms']]
ZONE_IDS = ('fog_harbor', 'clock_district', 'fog_woods')
HOME_ZONES = 12
# The zones of the first three chapters (3, 2 and 4) follow the 12 home zones.
EARLIER_ZONES = 12+3+2+4


def other_forms():
    """Every form in the repository outside chapter four."""
    forms = list(json.loads((ROOT / 'data/roster_001_151.json').read_text())['forms'])
    for path in json.loads((ROOT / 'data/roster_expansions.json').read_text())['packs']:
        if '/chapter4/' not in path:
            forms += json.loads((ROOT / path.removeprefix('res://')).read_text()).get('forms', [])
    return forms


class Mix(unittest.TestCase):
    def test_half_original_half_reused(self):
        original = {k for k, v in CHAPTER4_SPECIES.items() if v[5]}
        reused = set(CHAPTER4_SPECIES) - original
        self.assertEqual((6, 6), (len(original), len(reused)))
        self.assertEqual(CHAPTER4_ORIGINAL, original | {CHAPTER4_LEGEND})
        # The original ones: 6 wild families (three evolve) and the faceless one, 10 forms in all,
        # are in the package of chapter four.
        self.assertEqual(set(NEW_FORMS), {f for k in CHAPTER4_ORIGINAL for f in LINES[k]})
        self.assertEqual(10, len(NEW_FORMS))
        # Spheal appears in Tide town and in chapter four; the other borrowed species did not
        # appear before.
        earlier = set().union(*POOLS[:EARLIER_ZONES])
        self.assertEqual({'seel'}, reused & earlier)
        for key in reused:
            for table in (CHAPTER1_SPECIES, CHAPTER2_SPECIES, CHAPTER3_SPECIES):
                self.assertNotIn(key, table, key)
            self.assertNotIn(key, NEW_FORMS)
            self.assertEqual(1, START_STAGE[key], key)
        # Only two aggressive species (about 17%).
        self.assertEqual(2, sum(v[4] == 'aggressive' for v in CHAPTER4_SPECIES.values()))

    def test_display_names_and_dex(self):
        for key, (zh, *_rest) in CHAPTER4_SPECIES.items():
            self.assertEqual(FORMS[key], zh)
        self.assertEqual('无名者', FORMS['faceless'])
        self.assertEqual({f['dex'] for f in PACK['forms']}, set(range(9401, 9411)))
        # The faceless one is in the legendary egg pool like Elderheart, because the main game
        # needs every line to be obtainable.
        self.assertEqual(['faceless'], PACK['egg_tiers']['legendary'])
        self.assertEqual({f for tier in PACK['egg_tiers'].values() for f in tier},
                         {f['family_id'] for f in PACK['forms']})


class AssetTest(unittest.TestCase):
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
                    self.assertEqual(png_header(path), (fw * frames, fh * 8, 8, 6))
                    if Image is None:
                        continue
                    img = Image.open(path)
                    for row in range(8):
                        self.assertIsNotNone(img.crop((0, row * fh, fw, (row + 1) * fh)).getbbox())

    def test_web_and_battle_build_ship_the_sheets(self):
        silhouettes = json.loads((ROOT / 'data/battle_sprite_silhouettes.json').read_text())
        for key in NEW_FORMS + [k for k in CHAPTER4_SPECIES if k not in NEW_FORMS]:
            self.assertIn(key, WORLD['forms'])
            self.assertIn('wild_' + key + 'Idle', sprites)
            self.assertIn('/wild_' + key + 'Walk.png', FILES)
        for key in NEW_FORMS:
            w, h, _ = silhouettes[key]
            self.assertTrue(12 <= h <= 48 and 12 <= w <= 40, key)
        self.assertTrue((ROOT / 'docs/art/chapter4_creatures.png').exists())


class NameTest(unittest.TestCase):
    def test_unique_and_no_collision(self):
        forms = other_forms()
        keys = {f['id'] for f in forms}
        names = [(f['name_en'], f['name_zh']) for f in forms]
        mine = [(f['id'], f['name_en'], f['name_zh'], f['family_id']) for f in PACK['forms']]
        self.assertEqual(len(mine), len({m[2] for m in mine}))
        for key, en, zh, family in mine:
            self.assertNotIn(key, keys)
            for other_en, other_zh in names:
                self.assertFalse(one_off(en, other_en), (en, other_en))
                self.assertFalse(one_off(zh, other_zh), (zh, other_zh))
            # Within the package: forms of one evolution line may differ by one character,
            # different families may not.
            for k2, en2, zh2, family2 in mine:
                if k2 != key and family2 != family:
                    self.assertFalse(one_off(zh, zh2) or one_off(en, en2), (zh, zh2))


class Pools(unittest.TestCase):
    def test_pools_follow_the_zone_ids(self):
        for zid, pool in CHAPTER4_POOLS.items():
            self.assertEqual(len(WEIGHTS), len(pool), zid)
            self.assertEqual(pool, POOLS[Z(zid)], zid)
            self.assertTrue(set(pool) <= set(CHAPTER4_SPECIES))
            # The seventh place holds the rarest species of the zone.
            self.assertEqual(max(CHAPTER4_SPECIES[k][1] for k in pool),
                             CHAPTER4_SPECIES[pool[-1]][1])
        self.assertEqual(set().union(*CHAPTER4_POOLS.values()), set(CHAPTER4_SPECIES))
        self.assertNotIn(CHAPTER4_LEGEND, set().union(*POOLS))
        self.assertNotIn(CHAPTER3_LEGEND, set().union(*POOLS))
        # The old harbour is a town: none of its guaranteed species is aggressive.
        self.assertFalse(any(CHAPTER4_SPECIES[k][4] == 'aggressive'
                             for k in CHAPTER4_POOLS['fog_harbor']))

    def test_spawn_band_and_temper(self):
        f = Field([dict(partner=0), dict(partner=1)], False, seed=7)
        for zid in ZONE_IDS:
            z = Z(zid)
            for m in f.local[z].values():
                low, high = CHAPTER4_SPECIES[m['key']][2]
                self.assertTrue(low <= m['level'] <= high, m)
                self.assertEqual(POOLS[z].index(m['key']), m['rank'])
            self.assertTrue({m['key'] for m in f.local[z].values()} <= set(POOLS[z]), zid)
        for key, v in CHAPTER4_SPECIES.items():
            self.assertEqual(v[4], temper(key), key)
            self.assertEqual(v[4] == 'aggressive', key in AGGRESSIVE, key)
        for zid in ZONE_IDS:
            z = Z(zid)
            for m in f.local[z].values():
                if m['key'] in AGGRESSIVE:
                    self.assertTrue(calm_spot(z, m['home']), m)

    def test_wild_band_fits_five_badges(self):
        """Wild levels are 14 to 18; the cap with five badges is 20, and the wild does not exceed
        it.
        """
        from creatures.growth import level_cap
        for key, v in CHAPTER4_SPECIES.items():
            low, high = v[2]
            self.assertTrue(14 <= low <= high <= 18, key)
            self.assertLessEqual(high, level_cap(5))


class Lines(unittest.TestCase):
    def test_evolution_levels_match_the_band(self):
        self.assertEqual(set(CHAPTER4_EVOLUTION),
                         {k for k in CHAPTER4_SPECIES if len(LINES[k]) > 1})
        for key, gates in CHAPTER4_EVOLUTION.items():
            self.assertEqual(len(gates), len(LINES[key]) - 1, key)
            low, high = CHAPTER4_SPECIES[key][2]
            # Wild ones have not evolved yet: the requirement is at least the species' lowest
            # level + 1.
            self.assertGreater(gates[0], low, key)
            self.assertEqual(tuple(FAMILY_REQUIREMENTS[FAMILY[key]]), tuple(gates))
        for key in ('umbrellow', 'hazefox', 'paperkoi', 'faceless'):
            self.assertEqual([key], LINES[key])


class Kits(unittest.TestCase):
    """The stance of every new identity fits its moves: a ranged or support stance needs a
    damaging projectile (the same fallback rule as battle_config).
    """

    def test_stance_fits_the_kit(self):
        roles = json.loads((ROOT / 'data/identity/roles.json').read_text())['stances']
        for family in {f['family_id'] for f in PACK['forms']}:
            ident = json.loads((ROOT / 'data/identity' / (family + '.json')).read_text())
            self.assertEqual('chapter4', ident['batch'])
            for form, entry in ident['forms'].items():
                style = roles[entry['stance']]['move_style']
                moves = PACK['loadouts'][form]['moves']
                ranged = [m for m in moves if PACK['moves'][m]['kind'] in ('projectile', 'volley')
                          and float(PACK['moves'][m].get('power', 0)) > 0]
                damaging = [m for m in moves if float(PACK['moves'][m].get('power', 0)) > 0]
                self.assertTrue(damaging, form)
                if style in ('ranged', 'support'):
                    self.assertTrue(ranged, (form, entry['stance']))


if __name__ == '__main__':
    unittest.main()
