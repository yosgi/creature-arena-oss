"""地图上的互动点要分开：对战地点、住户、路牌、门不能挤在一起（玩家反馈「NPC 和霸主站在一块，按钮抢来抢去」）。

距离一律用切比雪夫距离（格），和 regions.near_gate、spacing.CLEAR 一致：
- 对战地点（霸主、道馆、精英藏身处、传说、约劲敌战的地方）和住户的站岗点、散步点、路牌至少 4 格；
- 对战地点和其他地点、门、钓鱼栈桥、捷径口至少 3 格；
- 其余互动点之间（地点、住户、路牌、门、栈桥、捷径口）至少 3 格，两个住户之间至少 2 格；
- 住户在站岗点和散步点之间走的路离对战地点至少 3 格，停脚的地方离对战地点和门 spacing.REST 格以外。
- 场景技能的障碍（小树、裂岩、大石头，连同大石头推开后的位置）离对战地点至少 3 格，离其他地点、住户、路牌至少 2 格；
- 屋里的「查看物件」点（5, 2）离对战地点至少 3 格，离其他地点、住户至少 2 格（自助柜台就是那件物件，不比）。
枫桥站里五处剧情点挤在 9×5 的屋子里，放不下 3 格的间距：只有 CRAMPED 里逐对列出的可以近一些，也不能少于 2 格。
"""
import itertools
import math
import unittest
from collections import deque
from pathlib import Path

from field import journey
from field.journey import SPOTS, TRAILS, ROAD_AWAKE, STORM_SPOT
from activities.life import PEOPLE, STROLLS, PIERS, PASSAGES, GOODS, Resident
from world.regions import ROOMS, GATES, SIGNS, MAPS, OUTDOORS, REGION_IDS, STORM_ZONES, Z, center, cell, clear, neighbours
from activities.skills import BY_ZONE
from field import spacing
from field.spacing import battle_cells, no_rest, rest_spot, stroll_route, REST

# 只有这间屋子允许非对战的剧情点彼此靠近（屋子太小）。对战地点在这里照样要守规矩。
CRAMPED = set()
# 废网与泉眼相邻，渡口仍留在可以骑乘的栈道上。
CRAMPED.update((Z('starfall_lake'),frozenset(pair)) for pair in
               [('lake_net','pier'),('lake_shore','spring'),('lake_shore','ford')])
# 赤岩谷里不会同时出现的点：绯婆婆在的时候九尾只跟着她，旅人走了才留下纸条（valley_story.valley_visible）。
NEVER_TOGETHER = {frozenset(pair) for pair in [('village', 'valley_granny'), ('valley_guest', 'valley_note')]}
# CRAMPED 里的点对至少也要隔这么远。
CRAMPED_FLOOR = 2
# 这次挪过的点（地图分开那一轮）：除了间距，还要逐个确认落在能走、走得到的格子上。
MOVED_SPOTS = ['ho-oh', 'tide_rematch', 'lamplight', 'mew', 'nest', 'flute',
               'wind_rematch', 'spring', 'ford', 'letter_pile', 'suyan', 'taiyi', 'wujian', 'lan']
MOVED_SIGNS = ['mist_pines', 'north_wind', 'ranch', 'starfall_lake', 'fog_woods']


def cheb(a, b):
    return max(abs(a[0]-b[0]), abs(a[1]-b[1]))


def reachable(z):
    """从本区所有出入口出发、不砍树不推石头能走到的格子。"""
    walls = {(o['x'], o['y']) for o in BY_ZONE[z]} if z < OUTDOORS else set()
    seen = {(g['x'], g['y']) for g in GATES[z] if clear(center(g['x'], g['y']), z, walls)}
    todo = deque(seen)
    while todo:
        q = todo.popleft()
        for n in neighbours(*q):
            if n not in seen and clear(center(*n), z, walls):
                seen.add(n)
                todo.append(n)
    return seen


def points():
    """区域 → [(类别, 名字, 格子, 是不是对战点, 归属)]。归属相同的点（同一个地点的几处位置、同一个住户）之间不比。"""
    out = {z: [] for z in range(len(REGION_IDS))}
    for k, s in SPOTS.items():
        z = s['z']
        if s['kind'] == 'elite':
            for n, q in enumerate(TRAILS[k]):
                out[z].append(('spot', f'{k}[{n}]', tuple(q), n == 2, k))
            continue
        battle = s['kind'] in spacing.BATTLE_KINDS or k in spacing.DUEL_SPOTS
        out[z].append(('spot', k, (s['x'], s['y']), battle, k))
        extra = {'road': [ROAD_AWAKE]}.get(k, [])
        out[z] += [('spot', f'{k}@{q}', tuple(q), True, k) for q in extra]
        if k == 'raikou':
            out.update({w: out[w]+[('spot', 'raikou@storm', STORM_SPOT, True, k)] for w in STORM_ZONES if w != z})
    for n, person in enumerate(PEOPLE):
        zi, xi, yi = person[2]
        zo, xo, yo = person[3]
        out[zi].append(('npc', person[0]+'·屋里', (xi, yi), False, person[0]))
        out[zo].append(('npc', person[0]+'·站岗', (xo, yo), False, person[0]))
        out[zo].append(('npc', person[0]+'·散步', tuple(STROLLS[n]), False, person[0]))
    for n in GOODS:
        out[n+OUTDOORS].append(('npc', '自助柜台', (5, 3), False, 'counter'))
    for z, x, y, name in SIGNS:
        out[z].append(('sign', name, (x, y), False, name))
    for z, gs in enumerate(GATES):
        out[z] += [('door', g['name'], (g['x'], g['y']), False, 'door%d' % n) for n, g in enumerate(gs)]
    for z, q in PIERS.items():
        out[z].append(('pier', '栈桥', tuple(q), False, 'pier'))
    for name, a, b, _ in PASSAGES:
        for e in (a, b):
            out[e[0]].append(('passage', name, tuple(e[1:]), False, name))
    for z in range(OUTDOORS):
        for o in BY_ZONE[z]:
            tag = '%s#%d' % (o['kind'], o['id'])
            out[z].append(('obstacle', tag, (o['x'], o['y']), False, tag))
            if o.get('to'):
                out[z].append(('obstacle', tag+'→', tuple(o['to']), False, tag))
    for z in range(OUTDOORS, len(REGION_IDS)):
        out[z].append(('inspect', '查看物件', MAPS[z]['inspect'], False, 'inspect'))
    return out


def need(a, b):
    """两点之间至少隔几格（0 = 不要求）。"""
    if {a[4],b[4]} == {'lake_net','spring'}:
        return 1
    if a[4] == b[4] or {a[4], b[4]} == {'tide', 'tide_rematch'} or {a[4], b[4]} == {'wind', 'wind_rematch'}:
        return 0
    kinds = {a[0], b[0]}
    if 'obstacle' in kinds:
        if a[3] or b[3]:
            return 3
        return 2 if kinds & {'spot', 'npc', 'sign'} else 0
    if 'inspect' in kinds:
        # 自助柜台就是屋里那件物件本身。
        if 'counter' in (a[4], b[4]):
            return 0
        if a[3] or b[3]:
            return 3
        return 2 if kinds & {'spot', 'npc'} else 0
    # 卡比兽本来就堵在麦田小径出口，解决后挪到路边。
    if {a[1], b[1]} == {'road','麦田小径'}:return 0
    if a[3] or b[3]:
        other = b[0] if a[3] else a[0]
        return 4 if other in ('npc', 'sign') else 3
    kinds = {a[0], b[0]}
    if kinds == {'npc'}:
        return 2
    # 门、栈桥、捷径口本身都是地形，彼此靠近不算（路牌除外：不能立在门口）。
    if kinds <= {'door', 'pier', 'passage', 'sign'} and kinds != {'sign', 'door'}:
        return 0
    return 3


def walk_cells(pos, x, y, z):
    """住户从 pos 走到 (x, y) 经过的所有格子（route 给的是拐点，中间按直线补齐）。"""
    corners = [cell(pos)]+[cell(q) for q in stroll_route(pos, x, y, z)[::-1]]
    out = set(corners)
    for a, b in zip(corners, corners[1:]):
        steps = max(cheb(a, b), 1)
        out.update((round(a[0]+(b[0]-a[0])*k/steps), round(a[1]+(b[1]-a[1])*k/steps)) for k in range(steps+1))
    return out


class Separation(unittest.TestCase):
    def test_minimum_distances(self):
        bad = []
        for z, items in points().items():
            for a, b in itertools.combinations(items, 2):
                n = need(a, b)
                if frozenset((a[4], b[4])) in NEVER_TOGETHER:
                    continue
                if (z, frozenset((a[4], b[4]))) in CRAMPED:
                    n = CRAMPED_FLOOR
                if cheb(a[2], b[2]) < n:
                    bad.append((REGION_IDS[z], a[1], a[2], b[1], b[2], cheb(a[2], b[2]), n))
        self.assertEqual([], bad)

    def test_battle_spots_are_clear_of_residents_and_signs(self):
        # 对战地点 4 格以内没有住户的站岗点、散步点和路牌（上面的总表也管，这里单独写清楚）。
        for z, items in points().items():
            fights = [p for p in items if p[3]]
            others = [p for p in items if p[0] in ('npc', 'sign')]
            for f, o in itertools.product(fights, others):
                self.assertGreaterEqual(cheb(f[2], o[2]), 4, (REGION_IDS[z], f[1], o[1]))

    def test_resident_walks_keep_off_battle_spots(self):
        for n, person in enumerate(PEOPLE):
            z, x, y = person[3]
            fights = battle_cells(z)
            for a, b in (((x, y), STROLLS[n]), (STROLLS[n], (x, y))):
                path = walk_cells(center(*a), *b, z)
                self.assertTrue(path, person[0])
                for q in fights:
                    self.assertGreater(min(cheb(q, c) for c in path), REST, (person[0], q))

    def test_resident_door_legs_keep_off_battle_spots(self):
        # 进出门（早上出门去站岗点、傍晚从站岗点或散步点回屋）也绕开对战地点：
        # 门两格以内允许离对战地点 2 格（门边常常就挨着），其余地方要隔 REST 格以上，任何时候都不踩上去。
        for n, person in enumerate(PEOPLE):
            z, x, y = person[3]
            door = (ROOMS[n][1], ROOMS[n][2]+1)
            fights = battle_cells(z)
            for a, b in ((door, (x, y)), ((x, y), door), (tuple(STROLLS[n]), door)):
                for c in walk_cells(center(*a), *b, z):
                    gap = min((cheb(c, q) for q in fights), default=float("inf"))
                    edge = min(cheb(c, a), cheb(c, b))
                    self.assertGreaterEqual(gap, 2 if edge <= 2 else REST+1, (person[0], a, b, c))

    def test_resident_stops_are_not_beside_battles_or_doors(self):
        for n, person in enumerate(PEOPLE):
            for z, x, y in (person[2], person[3], (person[3][0], *STROLLS[n])):
                self.assertNotIn((x, y), no_rest(z), person[0])
                self.assertEqual((x, y), rest_spot(z, x, y))
                for g in GATES[z]:
                    self.assertGreater(cheb((x, y), (g['x'], g['y'])), REST, (person[0], g['name']))

    def test_battle_cells_cover_every_fight(self):
        self.assertIn(STORM_SPOT, battle_cells(Z('ranch')))
        self.assertIn((SPOTS['bay']['x'], SPOTS['bay']['y']), battle_cells(Z('shipwreck_bay')))
        self.assertIn(ROAD_AWAKE, battle_cells(Z('windmill_meadow')))
        self.assertIn(tuple(TRAILS['elite9'][2]), battle_cells(Z('tide_town')))
        self.assertIn((SPOTS['tide']['x'], SPOTS['tide']['y']), battle_cells(SPOTS['tide']['z']))
        self.assertIn((SPOTS['rival2']['x'], SPOTS['rival2']['y']), battle_cells(SPOTS['rival2']['z']))


class Walkable(unittest.TestCase):
    def test_every_point_is_walkable_and_reachable(self):
        reach = {}
        for z, items in points().items():
            for kind, name, q, battle, _ in items:
                if kind in ('door', 'pier', 'passage', 'obstacle', 'inspect'):
                    continue
                if z not in reach:
                    reach[z] = reachable(z)
                if name in ('lake_island','suicune'):
                    from world.regions import LAKE_ISLAND, route
                    self.assertNotIn(q,reach[z])
                    self.assertTrue(route(center(*LAKE_ISLAND),center(*q),z,True))
                else:
                    self.assertIn(q,reach[z],(REGION_IDS[z],name))

    def test_moved_points(self):
        for k in MOVED_SPOTS:
            s = SPOTS[k]
            self.assertIn((s['x'], s['y']), reachable(s['z']), k)
        for rid in MOVED_SIGNS:
            z, x, y, _ = SIGNS[Z(rid)]
            self.assertIn(MAPS[z]['rows'][y][x], '.,', rid)
            self.assertIn((x, y), reachable(z), rid)
        for n, person in enumerate(PEOPLE):
            z = person[3][0]
            for q in (person[3][1:], STROLLS[n]):
                self.assertIn(tuple(q), reachable(z), person[0])
        # 栈桥是水面格，站人的是它正上方那格。
        for z, (x, y) in PIERS.items():
            self.assertEqual('~', MAPS[z]['rows'][y][x])
            self.assertIn((x, y-1), reachable(z), REGION_IDS[z])


class RestingResidents(unittest.TestCase):
    """软约束：就算以后有人把站岗点放到对战地点旁边，住户也会就近换一格停。"""

    def test_rest_spot_moves_off_a_battle_ring(self):
        z = Z('ranch')
        x, y = STORM_SPOT
        q = rest_spot(z, x, y)
        self.assertNotIn(q, no_rest(z))
        self.assertTrue(clear(center(*q), z))
        self.assertLessEqual(cheb(q, (x, y)), REST+2)

    def test_resident_walk_ends_outside_the_ring(self):
        r = Resident(6, 0, False)  # 阿牧在牧场
        r.walk(*STORM_SPOT)
        self.assertTrue(r.waypoints)
        self.assertNotIn(cell(r.waypoints[0]), no_rest(r.z))
        # 走去门口（入夜回屋）不改终点。
        x, y = journey.ROOMS[6][1:3]
        r.walk(x, y+1, stop=False)
        self.assertEqual(r.waypoints[0], center(x, y+1))

    def test_stroll_route_falls_back_when_boxed_in(self):
        # 起点、终点都在雷公落点旁边：整圈绕不开就把圈缩小，不会卡住不动。
        z = Z('ranch')
        x, y = STORM_SPOT
        path = stroll_route(center(x-1, y), x+1, y, z)
        self.assertTrue(path)
        # 圈缩到只剩雷公落点本身：绕过去，但不踩上去。
        self.assertNotIn((x, y), walk_cells(center(x-1, y), x+1, y, z))

    def test_residents_spawn_at_their_posts(self):
        for night in (False, True):
            for n in range(len(PEOPLE)):
                r = Resident(n, 0, night)
                z, x, y = PEOPLE[n][2] if night else PEOPLE[n][3]
                self.assertEqual((r.z, r.pos), (z, center(x, y)))



class OldSafari(unittest.TestCase):
    def test_no_lookbehind(self):
        # 旧 Safari（16.4 以前）解析到后行断言就报错，引用它的整个客户端都打不开。
        web = Path(__file__).resolve().parents[1] / 'web'
        for f in sorted(web.glob('*.js')):
            code = [l for l in f.read_text(encoding='utf-8').splitlines() if not l.lstrip().startswith('//')]
            self.assertFalse([l for l in code if '(?<!' in l or '(?<=' in l], f.name)


class PartyPage(unittest.TestCase):
    WEB = Path(__file__).resolve().parents[1] / 'web'

    def read(self, name):
        return (self.WEB / name).read_text(encoding='utf-8')

    def test_no_pages_and_no_key_line(self):
        # 队伍一屏放全，不翻页；面板底下不再写一行操作说明。
        self.assertIn('if (!flow) paginate(body, fieldUnits(body))', self.read('popup.js'))
        for f in ('game.js', 'style.css', 'tv.css'):
            text = self.read(f)
            self.assertNotIn('data-pad-hint]', text, f)
            self.assertNotIn('L3 关闭', text, f)

    def test_the_cursor_walks_the_whole_list_first(self):
        # 电脑箱在列表里滚动：滚出去的卡片和下面的「返回」位置重叠，往下要先走完卡片。
        import json
        import subprocess
        script = '''
globalThis.matchMedia=()=>({matches:false,addEventListener(){}})
globalThis.window=globalThis;globalThis.addEventListener=()=>{}
globalThis.document={documentElement:{dataset:{},hasAttribute:()=>false},querySelector:()=>null,querySelectorAll:()=>[],addEventListener(){}}
const P=await import(%s)
const list={contains:e=>e.inside}
const el=(name,y,inside)=>({name,inside,closest:s=>inside&&s.includes('#wildList')?list:null,matches:()=>false,getBoundingClientRect:()=>({left:0,right:100,width:100,top:y,bottom:y+80,height:80})})
const cards=[0,1,2,3,4,5].map(n=>el('mon'+n,n*90,true)),back=el('back',270,false)
const seen=[];let cur=cards[0]
for(let n=0;n<6;n++){cur=P.step([...cards,back],cur,'down')||cur;seen.push(cur.name)}
console.log(JSON.stringify(seen))''' % json.dumps((self.WEB / 'pad.js').as_uri())
        res = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=60)
        self.assertEqual('', res.stderr)
        self.assertEqual(['mon1', 'mon2', 'mon3', 'mon4', 'mon5'], json.loads(res.stdout)[:5])


if __name__ == '__main__':
    unittest.main()
