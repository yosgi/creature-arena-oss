"""稳定区域 ID：表只追加；在末尾加一片野外，室内的 ID、旧存档的位置和小灯条件都不变。"""
import importlib.util
import json
import unittest
from pathlib import Path

from world import regions
from rooms import saves
from world.regions import (ZONES, ROOM_TABLE, REGION_IDS, REGION_INDEX, OUTDOORS, ROOMS, TOWN, STORM_ZONES,
                     MAPS, GATES, SIGNS, UPSTAIRS, region_id, region_index)
from field.journey import LAMP_ROOMS, LAMP_KEY, SPOTS, TRACKS
from activities.life import PEOPLE, GOODS, PIERS

HERE = Path(__file__).resolve().parents[1] / 'server'
EXTRA = "dict(id='test_extra', name='测试野外', seed=12, density=2.4, wild=(6,10), sign=(32,21))"


def extended():
    """把 regions.py 原样再执行一遍，只在野外表末尾追加一片测试用的野外。"""
    source = (HERE / 'world/regions.py').read_text(encoding='utf-8')
    anchor = "NAMES = [a['name'] for a in ZONES]"
    assert source.count(anchor) == 1
    source = source.replace(anchor, 'ZONES.append(%s)\n%s' % (EXTRA, anchor))
    spec = importlib.util.spec_from_loader('regions_extended', loader=None)
    module = importlib.util.module_from_spec(spec)
    exec(compile(source, 'regions_extended', 'exec'), module.__dict__)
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
        # 已经写进存档的 ID 永远不能改名、挪位或删除；新区域只能接在表尾。
        outdoors = ['mist_pines', 'north_wind', 'moonview_cave', 'red_rock_valley', 'evergreen_wood',
                    'windmill_meadow', 'ranch', 'starfall_lake', 'rocky_shore', 'tide_town', 'white_sand',
                    'shipwreck_bay']
        rooms = ['room.lab', 'room.photo_studio', 'room.tackle_shop', 'room.bakery', 'room.lighthouse',
                 'room.windmill', 'room.herder_hut', 'room.herbalist', 'room.wreck_hold', 'room.miner_shelter']
        self.assertEqual(outdoors, [a['id'] for a in ZONES][:len(outdoors)])
        self.assertEqual(rooms, [r[0] for r in ROOM_TABLE][:len(rooms)])
        # 地形种子沿用旧下标，地图逐格不变。
        self.assertEqual(list(range(len(outdoors))), [a['seed'] for a in ZONES][:len(outdoors)])

    def test_rules_follow_ids_and_attributes(self):
        self.assertEqual('tide_town', REGION_IDS[TOWN])
        self.assertEqual(['windmill_meadow', 'ranch', 'starfall_lake'], [REGION_IDS[z] for z in STORM_ZONES])
        self.assertEqual({'room.lighthouse', 'room.photo_studio', 'room.wreck_hold', 'room.windmill',
                          'room.bakery', 'room.miner_shelter'}, {REGION_IDS[z] for z in LAMP_ROOMS})
        self.assertEqual({'room.lighthouse', 'room.photo_studio', 'room.wreck_hold'},
                         {REGION_IDS[z] for z in LAMP_KEY})
        # 每位住户住在同号的屋子里。
        for n, person in enumerate(PEOPLE):
            self.assertEqual(OUTDOORS+n, person[2][0])
        self.assertEqual({'room.lab', 'room.photo_studio', 'room.tackle_shop', 'room.bakery', 'room.herbalist',
                          'room.homing_hall', 'room.shipwright', 'room.maple_bakery'},
                         {ROOM_TABLE[n][0] for n in GOODS})
        self.assertTrue(all(z < OUTDOORS for z in PIERS))
        # 家乡的地点都在野外；第一章的剧情地点和枫桥道馆可以在新加的屋子里。
        # 灯塔里的旧照片也在屋里。
        ch1_rooms = {REGION_INDEX[k] for k in ('room.lighthouse', 'room.tide_gym', 'room.wind_gym', 'room.homing_tent', 'room.maple_gym', 'room.maple_station',
                                               'room.signal_tower', 'room.lane_seven',
                                               'room.sandstone_gym', 'room.deepwood_gym',
                                               'room.homing_hall', 'room.shipwright', 'room.fog_gym',
                                               'room.gorge_gym', 'room.lab_main', 'room.lab_archive',
                                               'room.wool_shed', 'room.dog_house', 'room.cheese_house', 'room.old_school', 'room.wreck_hold',
                                               'room.maple_bakery', 'room.sprout_lobby', 'room.sprout_checkup',
                                               'room.sprout_lab', 'room.sprout_canteen')}
        self.assertTrue(all(s['z'] < OUTDOORS or s['z'] in ch1_rooms for s in SPOTS.values()))
        self.assertTrue(all(a < OUTDOORS and b < OUTDOORS for _, _, a, b in TRACKS))
        # 每间屋子的门在所属野外里，出门回到那片野外。
        for n, (z, x, y, *_) in enumerate(ROOMS):
            self.assertEqual(REGION_INDEX[ROOM_TABLE[n][1]], z)
            if ROOM_TABLE[n][0] in UPSTAIRS:        # 楼上没有临街的门，楼梯下到同一栋楼的大厅
                self.assertEqual([REGION_INDEX[UPSTAIRS[ROOM_TABLE[n][0]][0]]], [g['to'] for g in GATES[OUTDOORS+n]])
                continue
            self.assertIn(OUTDOORS+n, [g['to'] for g in GATES[z]])
            self.assertEqual([z], [g['to'] for g in GATES[OUTDOORS+n]])
        self.assertEqual(len(SIGNS), OUTDOORS)


class AppendZone(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.ext = extended()

    def test_existing_maps_unchanged(self):
        ext = self.ext
        self.assertEqual(OUTDOORS+1, ext.OUTDOORS)
        self.assertEqual('test_extra', ext.REGION_IDS[OUTDOORS])
        # 旧野外的下标、地图、通路都不变。
        for z in range(OUTDOORS):
            self.assertEqual(REGION_IDS[z], ext.REGION_IDS[z])
            self.assertEqual(MAPS[z]['rows'], ext.MAPS[z]['rows'])
        # 室内整体后移一位，但 ID 和内容不变。
        for n, rid in enumerate(r[0] for r in ROOM_TABLE):
            self.assertEqual(OUTDOORS+n+1, ext.REGION_INDEX[rid])
            self.assertEqual(MAPS[OUTDOORS+n]['rows'], ext.MAPS[ext.REGION_INDEX[rid]]['rows'])
            self.assertEqual(ROOMS[n], ext.ROOMS[n])
        self.assertEqual(TOWN, ext.TOWN)
        self.assertEqual(STORM_ZONES, ext.STORM_ZONES)

    def test_old_save_keeps_rooms_and_lamp_condition(self):
        """v1 存档迁移成 v2 后，用加了野外的新表读：屋子还是那几间，小灯条件照样满足。"""
        v1 = json.loads((HERE.parent/'tests/fixtures'/'save_v1_sample.json').read_text(encoding='utf-8'))
        v2 = saves.upgrade(v1)
        now = saves.remap(v2, regions.region_index)
        later = saves.remap(v2, self.ext.region_index)
        to_ids = lambda module, rows: [{module.REGION_IDS[z] for z in row} for row in rows]
        self.assertEqual(to_ids(regions, now['finds']), to_ids(self.ext, later['finds']))
        self.assertEqual({'room.lighthouse', 'room.photo_studio'}, to_ids(self.ext, later['finds'])[0])
        # 运行时下标不同（室内后移），但指的是同一间屋。
        self.assertEqual({z+1 for z in now['finds'][0]}, set(later['finds'][0]))
        self.assertEqual(self.ext.REGION_INDEX['room.lighthouse'], later['players'][0]['region'])
        self.assertEqual(now['players'][0]['pos'], later['players'][0]['pos'])
        self.assertEqual(now['signs'], later['signs'])
        # 小灯：灯塔已读，按 ID 判断，和下标无关。
        lamp = {'room.lighthouse', 'room.photo_studio', 'room.wreck_hold', 'room.windmill',
                'room.bakery', 'room.miner_shelter'}
        read = lamp & to_ids(self.ext, later['finds'])[0]
        self.assertIn('room.lighthouse', read)
        self.assertEqual(lamp & to_ids(regions, now['finds'])[0], read)
        # 再存回去，得到同一份 v2。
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
