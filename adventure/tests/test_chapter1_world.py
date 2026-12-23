"""枫树林、果园坡、枫桥镇：地图与两间屋、通路、野生伙伴、碾压直投、旧存档里的第一章状态、路牌。

镇子本身（小火车、小活动、晨芽生物）见 test_maple_town。"""
import gzip
import json
import tempfile
import unittest
from collections import deque
from pathlib import Path
from unittest.mock import patch

from rooms import saves
from stories.chapter1 import fresh_state
from battle.encounter import member, reward
from creatures.field_data import (CHAPTER1_POOLS, CHAPTER1_SPECIES, CRUSH_GAP, GATE_CLEARANCE, LINES, POOLS)
from field.journey import GYM_STAFF, SPOTS
from world.regions import (GATES, MAPS, NAMES, OUTDOORS, ROOMS, SIGNS, SITES, ZONES, Z, cell, center, clear,
                     near_gate, neighbours, route, sign_landing, zone_grid)
from rooms.room import Room
from activities.skills import BY_ZONE
from field.wild import WORLD, Field, calm_spot

WOOD, ORCHARD, TOWNLET = Z('maple_wood'), Z('orchard_slope'), Z('maple_bridge')
TENT, GYM = Z('room.homing_tent'), Z('room.maple_gym')
NEW = (WOOD, ORCHARD, TOWNLET)


def setUpModule():
    """这些地方现在拦着「前面还在修路」；测试里先把路打开。"""
    from field.wild import Field
    Field.roadworks = frozenset()


def tearDownModule():
    from world.regions import ROADWORKS
    from field.wild import Field
    Field.roadworks = ROADWORKS


def field(solo=True, seed=5):
    f = Field([dict(partner=0), dict(partner=1)], solo, seed=seed)
    f.grace = [1e9, 1e9]
    return f


def gate(src, dest, name=None):
    return next(n for n, g in enumerate(GATES[src]) if g['to'] == dest and (name is None or g['name'] == name))


def worst(z):
    """最坏情况：本区所有场景技能的障碍都在（大石头原位和推过去的位置都挡着）。"""
    out = set()
    for o in BY_ZONE[z] if z < OUTDOORS else ():
        out.add((o['x'], o['y']))
        if 'to' in o:
            out.add(tuple(o['to']))
    return out


def walk(test, f, i, z, n):
    """让玩家 i 从当前位置真的走到 z 的第 n 个出入口并穿过去（服务端寻路，按帧推进）。"""
    g = GATES[z][n]
    f.act(i, 'interact', n)
    test.assertTrue(f.paths[i], (NAMES[z], g['name'], 'no route'))
    for _ in range(4000):
        f.tick(.075)
        if f.players[i]['region'] == g['to']:
            return g
    test.fail((NAMES[z], g['name'], 'never arrived'))


def cleared_gym_staff(f, leader, i=0):
    f.seen[i].update({k:'胜利' for k,s in GYM_STAFF.items() if s['leader']==leader})


class Helpers:
    """走到地点旁边、打开调查面板、按按钮。"""
    def look(self, f, k, i=0):
        s = SPOTS[k]
        p = f.players[i]
        p['region'] = s['z']
        s = f.nearest(i, k) or s
        p['pos'] = center(s['x'], s['y'])
        f.panel[i] = None
        f.act(i, 'site', k)
        a = f.view(i)['trip']['point']
        self.assertIsNotNone(a, k)
        return a

    def do(self, f, k, cmd, i=0):
        a = self.look(f, k, i)
        self.assertIn(cmd, [c for c, _ in a['buttons']], (k, a))
        f.act(i, 'resolve', [a['ticket'], cmd])
        return a

    def ids(self, f, z, i=0):
        f.players[i]['region'] = z
        return {s['id'] for s in f.view(i)['trip']['spots']}


class Layout(unittest.TestCase):
    def test_ids_and_shape(self):
        self.assertEqual(['maple_wood', 'orchard_slope', 'maple_bridge'], [a['id'] for a in ZONES[12:15]])
        self.assertEqual(['枫树林', '果园坡', '枫桥镇'], NAMES[12:15])
        self.assertEqual(['room.homing_tent', 'room.maple_gym'], WORLD['regionIds'][TENT:GYM+1])
        self.assertEqual([TOWNLET, TOWNLET], [ROOMS[TENT-OUTDOORS][0], ROOMS[GYM-OUTDOORS][0]])
        for z in NEW:
            rows = MAPS[z]['rows']
            self.assertEqual((64, 48), (len(rows[0]), len(rows)))
            self.assertGreaterEqual(sum(g['kind'] == 'gate' for g in GATES[z]), 2, NAMES[z])
            self.assertTrue(SITES[z])
        # 计划里的连接：北山垭口、松枫小径、果园石阶、枫果小道、车站坡道、枫桥。
        links = {(NAMES[a], NAMES[g['to']], g['name']) for a in range(OUTDOORS) for g in GATES[a] if g['kind'] == 'gate'}
        for row in [('北风山', '枫树林', '北山垭口'), ('雾松林', '枫树林', '松枫小径'), ('月见洞', '果园坡', '果园石阶'),
                    ('枫树林', '果园坡', '枫果小道'), ('果园坡', '枫桥镇', '车站坡道'), ('枫树林', '枫桥镇', '枫林小路')]:
            self.assertIn(row, links)
            self.assertIn((row[1], row[0], row[2]), links)
        # 北山垭口在北风山的北边，果园石阶在月见洞的北边，枫桥镇在果园坡的北边。
        self.assertLess(GATES[Z('north_wind')][gate(Z('north_wind'), WOOD)]['y'], 10)
        self.assertLess(GATES[Z('moonview_cave')][gate(Z('moonview_cave'), ORCHARD)]['y'], 10)
        self.assertLess(GATES[ORCHARD][gate(ORCHARD, TOWNLET)]['y'], 10)
        # 大地图：三片新区域各占一格，不和家乡重叠。
        grids = [zone_grid(z) for z in range(OUTDOORS)]
        self.assertEqual(len(grids), len(set(grids)))
        self.assertEqual([(1, -1), (2, -1), (2, -2)], grids[12:15])

    def test_looks_and_music_come_from_the_server(self):
        self.assertEqual(OUTDOORS, len(WORLD['looks']))
        self.assertEqual(len(WORLD['links']), len(WORLD['bends']))
        families = {'town', 'forest', 'sea', 'cave', 'mountain', 'meadow'}
        for look in WORLD['looks']:
            self.assertTrue(look['land'].startswith('#'))
            self.assertIn(look['music']['family'], families)
        self.assertEqual(dict(family='forest', variant='autumn'), WORLD['looks'][WOOD]['music'])
        self.assertEqual(dict(family='forest', variant='bright'), WORLD['looks'][ORCHARD]['music'])
        self.assertEqual(dict(family='town', variant='station'), WORLD['looks'][TOWNLET]['music'])
        self.assertEqual('station', WORLD['looks'][TOWNLET]['decor'])
        # 家乡的海边效果按属性（coast）而不是下标 >= 8。
        self.assertEqual([z >= 8 for z in range(12)], [WORLD['looks'][z]['coast'] for z in range(12)])
        self.assertFalse(any(WORLD['looks'][z]['coast'] for z in NEW))
        self.assertIn((32, 13, 'station'), MAPS[TOWNLET]['buildings'])


class Routes(unittest.TestCase):
    """验收 1：北风山 → 枫树林 → 枫桥镇；月见洞 → 果园坡 → 绕回月见洞。所有障碍都在也走得通。"""

    def path_through(self, legs):
        z = legs[0][0]
        start = center(32, 24)
        for src, dest, name in legs:
            self.assertEqual(z, src)
            g = GATES[src][gate(src, dest, name)]
            self.assertTrue(route(start, center(g['x'], g['y']), src, travel=True, blocked=worst(src)),
                            (NAMES[src], name))
            start, z = center(*g['landing']), dest
            self.assertTrue(clear(start, dest, worst(dest)), (NAMES[dest], 'landing'))
        return z

    def test_north_wind_to_maple_bridge(self):
        end = self.path_through([(Z('north_wind'), WOOD, '北山垭口'), (WOOD, TOWNLET, '枫林小路')])
        self.assertEqual(TOWNLET, end)

    def test_moonview_loop_through_the_orchard(self):
        end = self.path_through([(Z('moonview_cave'), ORCHARD, '果园石阶'), (ORCHARD, WOOD, '枫果小道'),
                                 (WOOD, Z('north_wind'), '北山垭口'), (Z('north_wind'), Z('moonview_cave'), '矿车道')])
        self.assertEqual(Z('moonview_cave'), end)
        # 也能原路回去，或者从果园坡上枫桥镇。
        self.assertEqual(Z('moonview_cave'), self.path_through([(ORCHARD, Z('moonview_cave'), '果园石阶')]))
        self.assertEqual(TOWNLET, self.path_through([(ORCHARD, TOWNLET, '车站坡道')]))

    def test_a_trainer_really_walks_both_routes(self):
        f = field()
        p = f.players[0]
        p.update(region=Z('north_wind'), pos=center(32, 24))
        walk(self, f, 0, Z('north_wind'), gate(Z('north_wind'), WOOD))
        walk(self, f, 0, WOOD, gate(WOOD, TOWNLET, '枫林小路'))
        self.assertEqual(TOWNLET, p['region'])
        p.update(region=Z('moonview_cave'), pos=center(32, 24))
        f.paths[0].clear()
        walk(self, f, 0, Z('moonview_cave'), gate(Z('moonview_cave'), ORCHARD))
        walk(self, f, 0, ORCHARD, gate(ORCHARD, Z('moonview_cave')))
        self.assertEqual(Z('moonview_cave'), p['region'])

    def test_every_chapter_zone_reachable_from_tide_town(self):
        """开放世界：从潮汐镇出发，三片新区域都能到，任何顺序、没有强制的一条路。"""
        seen, todo = {Z('tide_town')}, deque([Z('tide_town')])
        while todo:
            z = todo.popleft()
            for g in GATES[z]:
                if g['to'] < OUTDOORS and g['to'] not in seen:
                    seen.add(g['to'])
                    todo.append(g['to'])
        self.assertTrue(set(NEW) <= seen)
        # 每片新区域至少有两条路进来：去掉任意一条，仍然连得上家乡。
        for z in NEW:
            ins = [a for a in range(OUTDOORS) for g in GATES[a] if g['to'] == z]
            self.assertGreaterEqual(len(ins), 2, NAMES[z])


class Pools(unittest.TestCase):
    def test_pools_and_level_bands(self):
        self.assertEqual([CHAPTER1_POOLS[NAMES[z]] for z in NEW], [POOLS[z] for z in NEW])
        f = field(seed=11)
        found = {z: set() for z in NEW}
        for m in f.wild.values():
            if m['region'] in NEW:
                low, high = CHAPTER1_SPECIES[m['key']][2]
                self.assertTrue(low <= m['level'] <= high, m)
                self.assertEqual(POOLS[m['region']].index(m['key']), m['rank'])
                found[m['region']].add(m['key'])
        # 开局只随机抽取本区域的物种。
        for z in NEW:
            self.assertTrue(found[z] <= set(POOLS[z]), NAMES[z])
        # 0～1 枚徽章时进入枫树林：一部分是 6～7 级（能碾压），一部分更高（要先对战）。
        levels = [m['level'] for m in f.wild.values() if m['region'] == WOOD]
        self.assertTrue(any(v <= 7 for v in levels) and any(v >= 8 for v in levels))

    def test_mistmoth_comes_out_at_night(self):
        f = field()
        spot = SITES[WOOD][0]
        with patch.object(f.life, 'night', return_value=True), patch.object(f.eco, 'random', return_value=.1):
            self.assertEqual('mistmoth', f.spawn(WOOD, list(spot))['key'])
        # 白天抽到雾翅蛾会再抽一次。
        with patch.object(f.life, 'night', return_value=False), \
                patch.object(f.rng, 'choices', side_effect=[['mistmoth'], ['mapleling']]):
            self.assertEqual('mapleling', f.spawn(WOOD, list(spot))['key'])
        # 别的区域不受影响。
        with patch.object(f.life, 'night', return_value=True), patch.object(f.eco, 'random', return_value=.1):
            self.assertNotEqual('mistmoth', f.spawn(Z('ranch'), list(SITES[Z('ranch')][0]))['key'])
        # 果园坡也一样只在夜里出（评审 R4）。
        orchard = Z('orchard_slope')
        with patch.object(f.life, 'night', return_value=False), \
                patch.object(f.rng, 'choices', side_effect=[['mistmoth'], ['orchardgrub']]):
            self.assertEqual('orchardgrub', f.spawn(orchard, list(SITES[orchard][0]))['key'])
        # 点名要的物种（栖息地召唤、调试）白天也不换掉，稀有档跟着最终物种。
        with patch.object(f.life, 'night', return_value=False):
            self.assertEqual('mistmoth', f.spawn(WOOD, list(spot), 'mistmoth')['key'])
            m = f.spawn_chapter1(WOOD, list(spot), 'mistmoth')
            self.assertEqual(('mistmoth', 4), (m['key'], m['rank']))


class Badger(unittest.TestCase):
    """验收 5：凶猛的树洞獾不会刷在枫桥镇和通路 3 格以内。"""

    def assert_calm(self, m):
        x, y = cell(m['home'])
        self.assertFalse(near_gate(m['region'], x, y, GATE_CLEARANCE), m)
        self.assertFalse(ZONES[m['region']].get('town'), m)

    def test_initial_and_forced_spawns(self):
        for seed in range(4):
            f = field(seed=seed)
            for m in f.wild.values():
                if m['key'] == 'hollowbadger':
                    self.assert_calm(m)
            self.assertFalse([m for m in f.wild.values() if m['region'] == TOWNLET and m['key'] == 'hollowbadger'])
        f = field()
        # 故意在出入口旁边刷：会被挪到离出入口够远的地方。
        for g in GATES[WOOD]:
            for dx, dy in ((0, 0), (1, 0), (0, 1), (-2, 1), (3, -3)):
                m = f.spawn(WOOD, center(g['x']+dx, g['y']+dy), 'hollowbadger')
                self.assertEqual('hollowbadger', m['key'])
                self.assert_calm(m)
        # 枫桥镇整片都不行：换成本区的常见种。
        for spot in SITES[TOWNLET][:30]:
            self.assertNotEqual('hollowbadger', f.spawn(TOWNLET, list(spot), 'hollowbadger')['key'])
        # 随机补位、栖息地叫来的也一样。
        for _ in range(300):
            spot = list(f.rng.choice(SITES[WOOD]))
            m = f.spawn(WOOD, spot)
            if m['key'] == 'hollowbadger':
                self.assert_calm(m)

    def test_charging_badger_stops_short_of_a_gate(self):
        f = field()
        g = next(g for g in GATES[WOOD] if g['kind'] == 'gate')
        m = f.spawn(WOOD, center(16, 24), 'hollowbadger')
        m['pos'] = center(g['x'], g['y']-GATE_CLEARANCE-1) if g['y'] > 24 else center(g['x'], g['y']+GATE_CLEARANCE+1)
        before = list(m['pos'])
        target = center(g['x'], g['y'])
        f.run(m, target[0]-before[0], target[1]-before[1], 90)
        m['until'] = f.now+10
        for _ in range(40):
            f.step_wild(m, .1)
        self.assertTrue(calm_spot(WOOD, m['pos']), m['pos'])


class Crush(unittest.TestCase):
    """验收 2：0～1 枚徽章在枫树林，碾压直投只对 6～7 级个体可用，面板如实显示。"""

    def setUp(self):
        self.f = field()
        f = self.f
        f.players[0].update(region=WOOD, pos=center(30, 22))
        f.books[0][0] = member(f.books[0][0]['key'], 10, WOOD)

    def mon(self, level, key='mapleling'):
        f = self.f
        p = f.players[0]['pos']
        m = f.spawn(WOOD, [p[0]+40, p[1]], key)
        m.update(level=level, face=2)
        return m

    def test_cap_is_ten_with_up_to_one_badge(self):
        f = self.f
        self.assertEqual(10, f.level_cap(0))
        f.seen[0]['tide'] = '胜利'
        self.assertEqual(10, f.level_cap(0))
        # 封顶 10 级：怎么打都超不过，所以 8 级以上永远要先对战。
        top = f.books[0][0]
        for _ in range(30):
            top = reward(top, dict(key='crimsonhart', rank=5, level=10), LINES[top['key']], f.level_cap(0))
        self.assertEqual(10, top['level'])

    def test_only_six_and_seven_can_be_thrown_at(self):
        f = self.f
        for level in range(6, 11):
            m = self.mon(level)
            info = f.capture(0, m)
            if level <= 10-CRUSH_GAP:
                self.assertEqual('', info.reason, level)
                self.assertGreater(info.rate, 0, level)
            else:
                self.assertEqual('先对战', info.reason, level)
                self.assertEqual(0, info.rate, level)
            # 面板（野外画面）给的数据和规则一致：下标 7 是投球成功率，9 是不能直投的原因。
            row = next(r for r in f.view(0)['wild'] if r[0] == m['id'])
            self.assertEqual((info.rate, info.reason), (row[7], row[9]))
            f.take(m)
        # 稀有的红枫鹿即使只有 7 级也要先对战。
        m = self.mon(7, 'crimsonhart')
        self.assertEqual('稀有', f.capture(0, m).reason)

    def test_sign_tells_the_truth(self):
        f = self.f
        f.signs[0].add(WOOD)
        x, y = SIGNS[WOOD][1:3]
        f.players[0]['pos'] = center(x, y+1)
        f.read_sign(0, WOOD)
        self.assertIn('只有 Lv6–7 的能直接投球', f.view(0)['notice'][1])
        f.books[0][0] = member(f.books[0][0]['key'], 8, WOOD)
        self.assertIn('都要先对战', f.sign_report(0, WOOD))


class Encounters(Helpers, unittest.TestCase):

    def test_gym_is_an_ordinary_badge_location(self):
        f = field(solo=False)
        s = SPOTS['maple']
        self.assertEqual((GYM, 'gym', '枫叶徽章'), (s['z'], s['kind'], s['badge']))
        p = f.players[0]
        p.update(region=GYM, pos=center(s['x'], s['y']))
        cleared_gym_staff(f,'maple')
        f.act(0, 'site', 'maple')
        a = f.view(0)['trip']['point']
        # 双人道馆只能两人一起打（挑战流程、AI 第二席见 test_maple_gym）。
        self.assertEqual(['coop'], [c for c, _ in a['buttons']])
        f.seen[0]['maple'] = '胜利'
        self.assertEqual(1, f.badge_count(0))
        f.close_result(0)
        self.assertIn('枫叶徽章', f.view(0)['trip']['badges'])



class Eggs(Helpers, unittest.TestCase):
    """验收 3：旧存档里的两颗蛋分开存，读档后不混淆（第五章还在用）。"""

    def room(self, folder):
        r = Room()
        r.path = Path(folder)/'CH1EGGS0.gz'
        r.tokens = ['Alice', 'Bob']
        g = r.game
        for i in (0, 1):
            g.act(i, dict(rev=g.revision, action='ok', value=dict(name='小'+str(i), look=i)))
        for i in (0, 1):
            g.choose(i, [i])
        return r

    def restored(self, r):
        back = Room()
        back.path = r.path
        self.assertTrue(saves.restore(back, 'Alice'))
        return back.game.field

    def test_two_eggs_round_trip(self):
        with tempfile.TemporaryDirectory() as folder:
            r = self.room(folder)
            f = r.game.field
            f.ch1['eggs']['shelter'].update(state='hatched', how='lure', at=12.5)
            f.ch1['lost'].update(pup='escort', seat=1, met=True)
            saves.checkpoint(r)
            raw = json.loads(gzip.decompress(r.path.read_bytes()))
            self.assertEqual(2, raw['version'])
            eggs = raw['chapter1']['eggs']
            self.assertEqual('hatched', eggs['shelter']['state'])
            self.assertEqual(dict(state='carried', holder='小满'), eggs['xiaoman'])
            back = self.restored(r)
            # 跟随已经撤掉：正带着的读回来就当送到家了。
            self.assertEqual('home', back.ch1['lost']['pup'])
            self.assertEqual(f.ch1['eggs'], back.ch1['eggs'])
            # 反过来：救助站的蛋还在树洞里，小满的蛋照样是她带着。
            f.ch1['eggs']['shelter'].update(state='lost', how=None, at=None)
            saves.checkpoint(r)
            back = self.restored(r)
            self.assertEqual('lost', back.ch1['eggs']['shelter']['state'])
            self.assertEqual('carried', back.ch1['eggs']['xiaoman']['state'])

    def test_a_bad_or_old_save_never_swaps_the_eggs(self):
        with tempfile.TemporaryDirectory() as folder:
            r = self.room(folder)
            saves.checkpoint(r)
            raw = json.loads(gzip.decompress(r.path.read_bytes()))
            # 坏数据：小满的蛋被写成「孵化了」、救助站的蛋缺失。读回来各归各位。
            raw['chapter1']['eggs'] = {'xiaoman': {'state': 'hatched'}, 'shelter': 'oops'}
            r.path.write_bytes(gzip.compress(json.dumps(raw).encode()))
            back = self.restored(r)
            self.assertEqual('carried', back.ch1['eggs']['xiaoman']['state'])
            self.assertEqual('lost', back.ch1['eggs']['shelter']['state'])
            # 旧存档（第一章之前写的）没有 chapter1：读成初始状态。
            raw.pop('chapter1')
            r.path.write_bytes(gzip.compress(json.dumps(raw).encode()))
            self.assertEqual(fresh_state(), self.restored(r).ch1)



class Signposts(unittest.TestCase):
    def test_signs_unlock_and_warp(self):
        for z in NEW:
            _, x, y, name = SIGNS[z]
            self.assertEqual(NAMES[z]+'路牌', name)
            self.assertIn(MAPS[z]['rows'][y][x], '.,=' if ZONES[z].get('town') else '.,')   # 大城镇的路牌立在广场的石板上
            self.assertTrue(route(center(32, 24), center(*sign_landing(z)), z, travel=True, blocked=worst(z)))
        f = field()
        for z in NEW:
            x, y = SIGNS[z][1:3]
            f.players[0].update(region=z, pos=center(x, y+1))
            f.act(0, 'sign', z)
            self.assertIn(z, f.signs[0])
        self.assertTrue(set(NEW) <= set(f.view(0)['signs']))
        f.players[0].update(region=Z('tide_town'), pos=center(*sign_landing(Z('tide_town'))))
        f.act(0, 'warp', WOOD)
        self.assertEqual(WOOD, f.players[0]['region'])
        # 路牌说明：本区调查进度，加上第一章的碾压直投说明。
        self.assertIn('碾压直投', f.sign_report(0, TOWNLET))

    def test_field_skill_corners_stay_optional(self):
        for z in NEW:
            self.assertTrue(1 <= len(BY_ZONE[z]) <= 3, NAMES[z])
            for o in BY_ZONE[z]:
                self.assertEqual(o['purpose'] in ('cache', 'habitat'), True)
                self.assertFalse(near_gate(z, o['x'], o['y'], 4), o)


if __name__ == '__main__':
    unittest.main()
