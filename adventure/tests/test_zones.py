"""Stable region ids: the tables only grow. With one more zone at the end, room ids, positions in
old saves and the lamp condition stay the same.
"""
import importlib
import importlib.util
import json
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

import world
from activities.life import GOODS, PEOPLE, PIERS
from rooms import saves
from stories.homes import ROOMS as HOMES
from stories.lamplight import LAMP_KEY, LAMP_ROOMS
from world import regions
from world.places import SPOTS, TRACKS
from world.regions import (
    GATES, MAPS, OUTDOORS, REGION_IDS, REGION_INDEX, ROOMS, ROOM_TABLE, SIGNS, STORM_ZONES,
    TOWN, UPSTAIRS, ZONES, region_id, region_index,
)

HERE = Path(__file__).resolve().parents[1] / 'server'
EXTRA = "dict(id='test_extra', name='测试野外', seed=12, density=2.4, wild=(6,10), sign=(32,21))"


def extended():
    """A second copy of the world whose zone table has one more zone at its end."""
    source = (HERE / 'world/zones.py').read_text(encoding='utf-8')
    anchor = "NAMES = [a['name'] for a in ZONES]"
    assert source.count(anchor) == 1
    source = source.replace(anchor, 'ZONES.append(%s)\n%s' % (EXTRA, anchor))
    spec = importlib.util.spec_from_loader('world.zones', loader=None)
    zones = importlib.util.module_from_spec(spec)
    exec(compile(source, 'extended zones', 'exec'), zones.__dict__)
    built = ('world.terrain', 'world.furniture', 'world.looks', 'world.seas', 'world.regions')
    package = dict(vars(world))
    with patch.dict(sys.modules, {'world.zones': zones}):
        for name in built:
            sys.modules.pop(name, None)
        module = importlib.import_module('world.regions')
    # Importing also stores the new modules as attributes of the package; put the real ones back.
    vars(world).update(package)
    return module


class Ids(unittest.TestCase):
    def test_ids_are_unique_and_shaped(self):
        self.assertEqual(len(REGION_IDS), len(set(REGION_IDS)))
        self.assertEqual(len(MAPS), len(REGION_IDS))
        for z, rid in enumerate(REGION_IDS):
            self.assertEqual(z < OUTDOORS, not rid.startswith('room.'), rid)
            self.assertEqual(z, region_index(rid))
            self.assertEqual(rid, region_id(z))
        self.assertIsNone(region_index('nowhere'))
        self.assertIsNone(region_index(3))
        self.assertIsNone(region_id(len(REGION_IDS)))
        self.assertIsNone(region_id('tide_town'))
        self.assertIsNone(region_id(True))

    def test_tables_only_grow(self):
        # Ids that are in save files can never be renamed, moved or deleted; new regions go to the
        # end of the table.
        outdoors = ['mist_pines', 'north_wind', 'moonview_cave', 'red_rock_valley',
                    'evergreen_wood', 'windmill_meadow', 'ranch', 'starfall_lake', 'rocky_shore',
                    'tide_town', 'white_sand', 'shipwreck_bay']
        rooms = ['room.lab', 'room.photo_studio', 'room.tackle_shop', 'room.bakery',
                 'room.lighthouse', 'room.windmill', 'room.herder_hut', 'room.herbalist',
                 'room.wreck_hold', 'room.miner_shelter']
        self.assertEqual(outdoors, [a['id'] for a in ZONES][:len(outdoors)])
        self.assertEqual(rooms, [r[0] for r in ROOM_TABLE][:len(rooms)])
        # Terrain seeds follow the old indexes, so every cell of the maps stays the same.
        self.assertEqual(list(range(len(outdoors))), [a['seed'] for a in ZONES][:len(outdoors)])

    def test_rules_follow_ids_and_attributes(self):
        self.assertEqual('tide_town', REGION_IDS[TOWN])
        self.assertEqual(['windmill_meadow', 'ranch', 'starfall_lake'],
                         [REGION_IDS[z] for z in STORM_ZONES])
        self.assertEqual({'room.lighthouse', 'room.photo_studio', 'room.wreck_hold',
                          'room.windmill', 'room.bakery', 'room.miner_shelter'},
                         {REGION_IDS[z] for z in LAMP_ROOMS})
        self.assertEqual({'room.lighthouse', 'room.photo_studio', 'room.wreck_hold'},
                         {REGION_IDS[z] for z in LAMP_KEY})
        # Every resident lives in the house with the same number.
        for n, person in enumerate(PEOPLE):
            self.assertEqual(OUTDOORS+n, person[2][0])
        self.assertEqual({'room.lab', 'room.photo_studio', 'room.tackle_shop', 'room.bakery',
                          'room.herbalist', 'room.homing_hall', 'room.shipwright',
                          'room.maple_bakery'}, {ROOM_TABLE[n][0] for n in GOODS})
        self.assertTrue(all(z < OUTDOORS for z in PIERS))
        # Places of the home zones are outdoors; story places of chapter one and the Maple gym may
        # be in newer rooms, and the old photo is inside the lighthouse.
        ch1_rooms = {REGION_INDEX[k]
                     for k in ('room.lighthouse', 'room.tide_gym', 'room.wind_gym',
                               'room.homing_tent', 'room.maple_gym', 'room.maple_station',
                               'room.signal_tower', 'room.lane_seven', 'room.sandstone_gym',
                               'room.deepwood_gym', 'room.homing_hall', 'room.shipwright',
                               'room.fog_gym', 'room.gorge_gym', 'room.lab_main',
                               'room.lab_archive', 'room.wool_shed', 'room.dog_house',
                               'room.cheese_house', 'room.old_school', 'room.wreck_hold',
                               'room.maple_bakery', 'room.sprout_lobby', 'room.sprout_checkup',
                               'room.sprout_lab', 'room.sprout_canteen', 'room.windmill',
                               'room.reed_hut', 'room.north_shed', 'room.north_home')}
        ch1_rooms |= HOMES
        self.assertTrue(all(s['z'] < OUTDOORS or s['z'] in ch1_rooms for s in SPOTS.values()))
        self.assertTrue(all(a < OUTDOORS and b < OUTDOORS for _, _, a, b in TRACKS))
        # The door of every room is in its own zone, and leaving goes back there.
        for n, (z, x, y, *_) in enumerate(ROOMS):
            self.assertEqual(REGION_INDEX[ROOM_TABLE[n][1]], z)
            # floors upstairs have no street door; the stairs lead to the lobby of the same
            # building
            if ROOM_TABLE[n][0] in UPSTAIRS:
                self.assertEqual(REGION_INDEX[UPSTAIRS[ROOM_TABLE[n][0]][0]],
                                 GATES[OUTDOORS+n][0]['to'])
                continue
            self.assertIn(OUTDOORS+n, [g['to'] for g in GATES[z]])
            self.assertEqual(z, GATES[OUTDOORS+n][0]['to'])
            self.assertTrue(all(g['kind'] == 'stairs' for g in GATES[OUTDOORS+n][1:]))
        self.assertEqual(len(SIGNS), OUTDOORS)


class AppendZone(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.ext = extended()

    def test_existing_maps_unchanged(self):
        ext = self.ext
        self.assertEqual(OUTDOORS+1, ext.OUTDOORS)
        self.assertEqual('test_extra', ext.REGION_IDS[OUTDOORS])
        # Indexes, maps and roads of the old zones do not change.
        for z in range(OUTDOORS):
            self.assertEqual(REGION_IDS[z], ext.REGION_IDS[z])
            self.assertEqual(MAPS[z]['rows'], ext.MAPS[z]['rows'])
        # All rooms move by one index, but ids and content stay the same.
        for n, rid in enumerate(r[0] for r in ROOM_TABLE):
            self.assertEqual(OUTDOORS+n+1, ext.REGION_INDEX[rid])
            self.assertEqual(MAPS[OUTDOORS+n]['rows'], ext.MAPS[ext.REGION_INDEX[rid]]['rows'])
            self.assertEqual(ROOMS[n], ext.ROOMS[n])
        self.assertEqual(TOWN, ext.TOWN)
        self.assertEqual(STORM_ZONES, ext.STORM_ZONES)

    def test_old_save_keeps_rooms_and_lamp_condition(self):
        """A v1 save migrated to v2 and read with the longer table: the rooms are the same ones,
        and the lamp condition still holds.
        """
        v1 = json.loads(
            (HERE.parent/'tests/fixtures'/'save_v1_sample.json').read_text(encoding='utf-8'))
        v2 = saves.upgrade(v1)
        now = saves.remap(v2, regions.region_index)
        later = saves.remap(v2, self.ext.region_index)
        to_ids = lambda module, rows: [{module.REGION_IDS[z] for z in row} for row in rows]
        self.assertEqual(to_ids(regions, now['finds']), to_ids(self.ext, later['finds']))
        self.assertEqual({'room.lighthouse', 'room.photo_studio'},
                         to_ids(self.ext, later['finds'])[0])
        # A different index at runtime, but the same room.
        self.assertEqual({z+1 for z in now['finds'][0]}, set(later['finds'][0]))
        self.assertEqual(self.ext.REGION_INDEX['room.lighthouse'], later['players'][0]['region'])
        self.assertEqual(now['players'][0]['pos'], later['players'][0]['pos'])
        self.assertEqual(now['signs'], later['signs'])
        # The lamp: the lighthouse was read, which is checked by id and not by index.
        lamp = {'room.lighthouse', 'room.photo_studio', 'room.wreck_hold', 'room.windmill',
                'room.bakery', 'room.miner_shelter'}
        read = lamp & to_ids(self.ext, later['finds'])[0]
        self.assertIn('room.lighthouse', read)
        self.assertEqual(lamp & to_ids(regions, now['finds'])[0], read)
        # Saving again gives the same v2 data.
        self.assertEqual(v2['finds'], saves.remap(later, self.ext.region_id)['finds'])
        self.assertEqual(v2['players'], saves.remap(later, self.ext.region_id)['players'])

    def test_extra_zone_is_playable(self):
        ext = self.ext
        z = ext.REGION_INDEX['test_extra']
        self.assertEqual(ext.WIDTH, len(ext.MAPS[z]['rows'][0]))
        self.assertTrue(ext.SITES[z])
        self.assertEqual('测试野外路牌', ext.SIGNS[z][3])


if __name__ == '__main__':
    unittest.main()
