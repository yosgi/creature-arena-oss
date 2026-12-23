"""第四章的世界：三片区域挂在星落湖东边、雾林小火车两头都通、钟楼区北边正中留给第五章、无球道馆（规矩 + 不能邀请同行）、
托球日（交球、不能投球、按人的记号、伙伴自愿战只有初始伙伴、拒绝 / 过期 / 撤退 / 断线后都还能再来、球只还一次）、
钟楼停摆的齿轮线、阿岸、无名者、存档往返和坏数据、所有入口不抛异常、文案不出现禁用的字眼。

照抄 test_chapter3_world 的结构。部署机上没有 Pillow / numpy：顶层不导入它们（test_deploy_deps）。"""
import gzip
import json
import math
import tempfile
import unittest
from collections import deque
from pathlib import Path
from unittest.mock import patch

from stories import chapter4
from field import journey
from rooms import saves
from stories.chapter4 import ALL_MARKS, FACELESS, GEARS, GOALS, GYM, HOLD, MARKS, STORY, SWARM, fresh_state
from creatures.field_data import FAMILY
from world.regions import (FURNITURE, GATES, MAPS, NAMES, OUTDOORS, ROOM_TABLE, ROOMS, SITES, ZONES, Z, center, clear,
                     route, zone_grid)
from rooms.room import Room
from activities.skills import BY_ZONE, OBSTACLES
from test_chapter1_world import setUpModule, tearDownModule, Helpers, cleared_gym_staff, field, gate, walk, worst
from battle.trials import Trial
from field.wild import WORLD

ROOT = Path(__file__).resolve().parents[2]
ZONE_IDS = ('fog_harbor', 'clock_district', 'fog_woods')
HARBOR, CLOCK, WOODS = (Z(z) for z in ZONE_IDS)
NEW = (HARBOR, CLOCK, WOODS)
ROOM_IDS = ('room.homing_hall', 'room.shipwright', 'room.fog_gym')
EARLIER = {z for z in range(OUTDOORS) if ZONES[z].get('chapter') in (1, 2, 3)}
CH4_KEYS = {k for k, s in journey.SPOTS.items()
            if (s['z'] if s['z'] < OUTDOORS else ROOMS[s['z'] - OUTDOORS][0]) in NEW}
FORBIDDEN = ('白川', '实验', '十年')
OTHER_GYMS = ('tide', 'wind', 'maple', 'sandstone', 'deepwood')


def win(f, i, *keys):
    for k in keys:
        f.seen[i][k] = '胜利'


def buttons(a):
    return [c for c, _ in a['buttons']]


class Layout(unittest.TestCase):
    def test_ids_shape_and_rooms(self):
        self.assertEqual(['雾港古城', '钟楼区', '城外雾林'], [NAMES[z] for z in NEW])
        for z in NEW:
            self.assertEqual(4, ZONES[z]['chapter'])
            rows = MAPS[z]['rows']
            self.assertEqual((64, 48), (len(rows[0]), len(rows)))
            self.assertGreaterEqual(sum(g['kind'] == 'gate' for g in GATES[z]), 2, NAMES[z])
            self.assertTrue(SITES[z])
        for rid, home in zip(ROOM_IDS, (HARBOR, HARBOR, CLOCK)):
            self.assertIn(rid, WORLD['regionIds'])
            self.assertEqual(home, ROOMS[Z(rid) - OUTDOORS][0])
        grids = [zone_grid(z) for z in range(OUTDOORS)]
        self.assertEqual(len(grids), len(set(grids)))
        # 方位：钟楼区在古城北边，雾林在古城西边、星落湖东边。
        self.assertEqual((zone_grid(HARBOR)[0], zone_grid(HARBOR)[1] - 1), zone_grid(CLOCK))
        self.assertEqual((zone_grid(HARBOR)[0] - 1, zone_grid(HARBOR)[1]), zone_grid(WOODS))
        self.assertEqual((zone_grid(Z('starfall_lake'))[0] + 1, zone_grid(Z('starfall_lake'))[1]), zone_grid(WOODS))
        self.assertTrue(ZONES[HARBOR].get('town'))

    def test_north_edge_of_the_clock_district_is_left_free(self):
        """和第五章的约定：钟楼区北边正中三分之一不放出入口、建筑，也没有水面。"""
        lo, hi = 64 // 3, 2 * 64 // 3
        for g in GATES[CLOCK]:
            # 第五章接进来的雷雨栈桥（北口正中 (32,5) 通断崖风道）就是给这一段留的，其余出入口都不能占。
            if g['name'] == '雷雨栈桥' and (g['x'], g['y']) == (32, 5) and g['to'] == Z('cliff_wind'):
                continue
            self.assertFalse(lo <= g['x'] <= hi and g['y'] <= 6, g)
        for x, y, kind in MAPS[CLOCK]['buildings']:
            size = 1 if kind in ('mill', 'light', 'signal', 'clocktower') else 3 if kind in ('station', 'elder_tree') else 2
            self.assertFalse(x + size >= lo and x - size <= hi and y - 2 <= 8, (x, y, kind))
        rows = MAPS[CLOCK]['rows']
        for y in range(0, 7):
            self.assertNotIn('~', rows[y][lo:hi + 1], y)
        # 那一段北缘离得最近的路面能走到（第五章接一条路进来时不用再改地形）。
        self.assertTrue(any(rows[y][x] in '.,=' for y in range(2, 5) for x in range(lo, hi + 1)))

    def test_skill_obstacles_follow_the_last_id(self):
        mine = [o for o in OBSTACLES if o['z'] in NEW]
        self.assertEqual([37, 38, 39], sorted(o['id'] for o in mine))
        self.assertEqual(list(range(len(OBSTACLES))), sorted(o['id'] for o in OBSTACLES))
        for z in NEW:
            self.assertTrue(1 <= len(BY_ZONE[z]) <= 3, NAMES[z])
            for o in BY_ZONE[z]:
                self.assertIn(o['purpose'], ('cache', 'habitat'))

    def test_looks_from_the_server(self):
        music = [WORLD['looks'][z]['music'] for z in NEW]
        self.assertEqual([dict(family='town', variant='harbor'), dict(family='town', variant='belfry'),
                          dict(family='forest', variant='fogwood')], music)
        for z in NEW:
            self.assertTrue(WORLD['looks'][z]['fog'])
            self.assertTrue(WORLD['looks'][z]['mist'])
        audio = (Path(__file__).parents[1] / 'web/audio.js').read_text()
        places = (Path(__file__).parents[1] / 'web/places.js').read_text()
        world_js = (Path(__file__).parents[1] / 'web/world.js').read_text()
        for v in ('harbor:', 'belfry:', 'fogwood:', 'fogDown'):
            self.assertIn(v, audio)
        for rid in ROOM_IDS:
            self.assertIn(rid, places)
        self.assertIn('look.fog', places)
        self.assertIn("kind==='clocktower'", world_js)
        self.assertIn((16, 14, 'clocktower'), [tuple(b) for b in MAPS[CLOCK]['buildings']])


class Routes(unittest.TestCase):
    """开放世界：不经过第一、二、三章的野外，从潮汐镇也能走到三片新区域；雾林小火车两头都通。"""

    def test_reachable_without_other_chapters(self):
        start = Z('tide_town')
        seen, todo = {start}, deque([start])
        while todo:
            z = todo.popleft()
            for g in GATES[z]:
                to = g['to']
                if to < OUTDOORS and to not in seen and to not in EARLIER:
                    seen.add(to)
                    todo.append(to)
        self.assertTrue(set(NEW) <= seen)
        for z in NEW:
            ins = [a for a in range(OUTDOORS) for g in GATES[a] if g['to'] == z]
            self.assertGreaterEqual(len(ins), 2, NAMES[z])

    def test_planned_connections(self):
        links = {(NAMES[a], NAMES[g['to']], g['name']) for a in range(OUTDOORS) for g in GATES[a] if g['kind'] == 'gate'}
        for row in [('星落湖', '城外雾林', '湖东雾桥'), ('城外雾林', '雾港古城', '雾林石门'),
                    ('钟楼区', '雾港古城', '钟楼长街'), ('钟楼区', '城外雾林', '城墙外小道'),
                    ('枫桥镇', '城外雾林', '雾林小火车')]:
            self.assertIn(row, links)
            self.assertIn((row[1], row[0], row[2]), links)

    def test_train_runs_both_ways(self):
        f = field()
        bridge = Z('maple_bridge')
        f.players[0].update(region=bridge, pos=center(32, 24))
        g = walk(self, f, 0, bridge, gate(bridge, WOODS, '雾林小火车'))
        self.assertEqual(WOODS, f.players[0]['region'])
        self.assertTrue(clear(center(*g['landing']), WOODS))
        walk(self, f, 0, WOODS, gate(WOODS, bridge, '雾林小火车'))
        self.assertEqual(bridge, f.players[0]['region'])
        # 湖东雾桥也真的走得过去。
        lake = Z('starfall_lake')
        f.players[0].update(region=lake, pos=center(32, 41))
        walk(self, f, 0, lake, gate(lake, WOODS, '湖东雾桥'))
        self.assertEqual(WOODS, f.players[0]['region'])

    def test_every_gate_and_spot_walkable_with_all_obstacles(self):
        for z in NEW:
            for g in GATES[z]:
                if g['to'] >= OUTDOORS:
                    continue
                self.assertTrue(clear(center(*g['landing']), g['to']))
            first = GATES[z][0]
            for g in GATES[z][1:]:
                self.assertTrue(route(center(first['x'], first['y']), center(g['x'], g['y']), z, travel=True,
                                      blocked=worst(z)), (NAMES[z], first['name'], g['name']))
        for k in CH4_KEYS:
            s = journey.SPOTS[k]
            if s['z'] < OUTDOORS:
                g = GATES[s['z']][0]
                self.assertTrue(route(center(g['x'], g['y']), center(s['x'], s['y']), s['z'], True,
                                      blocked=worst(s['z'])), k)
            else:
                exit = GATES[s['z']][0]
                self.assertTrue(route(center(exit['x'], exit['y']-1), center(s['x'], s['y']), s['z'], True), k)


class Gym(Helpers, unittest.TestCase):
    def test_code_then_badge_six_and_never_a_catch(self):
        f = field()
        win(f, 0, *OTHER_GYMS)
        s = journey.SPOTS[GYM]
        self.assertEqual(('雾港徽章', 'horolynx', 19), (s['badge'], s['form'], s['level']))
        self.assertTrue(s['no_catch'] and s['code'])
        # 还没立规矩：只有「答应雾港规矩」，直接发请求也被服务端挡下。
        a = self.look(f, GYM)
        self.assertEqual(['code'], buttons(a))
        f.request(0, GYM, False)
        self.assertIsNone(f.fights[0])
        cleared_gym_staff(f,GYM)
        self.do(f, GYM, 'code')
        self.assertTrue(f.ch4['code'][0])
        self.assertIn(chapter4.CODE_LOG, json.dumps(f.log, ensure_ascii=False))
        self.assertIn('fight', buttons(self.look(f, GYM)))
        self.do(f, GYM, 'fight')
        self.assertIsInstance(f.fights[0], Trial)
        f.finish(0, 'A')
        f.close_result(0)
        self.assertEqual(6, f.badge_count(0))
        self.assertIn('雾港徽章', f.view(0)['trip']['badges'])
        self.assertNotIn('befriend', buttons(self.look(f, GYM)))
        # 规矩只立一次；馆主赛后换一段话。
        self.assertEqual(chapter4.WUJIAN['after'], self.look(f, 'wujian')['text'])

    def test_no_catch_is_checked_on_the_server(self):
        """就算客户端伪造了「邀请同行」，带 no_catch 的地点和托球中的人都收不到伙伴。"""
        f = field()
        for k in (GYM, SWARM):
            win(f, 0, k)
            before = len(f.books[0])
            s = journey.SPOTS[k]
            f.players[0].update(region=s['z'], pos=center(s['x'], s['y']))
            f.panel[0] = (k, 99)
            with patch.object(type(f), 'actions', lambda self, i: dict(buttons=[['befriend', 'x']])):
                f.act(0, 'resolve', [99, 'befriend'])
            self.assertEqual(before, len(f.books[0]), k)
            self.assertNotIn('caught:' + k, f.seen[0])

    def test_badge_works_with_zero_badges(self):
        f = field()
        cleared_gym_staff(f,GYM)
        self.do(f, GYM, 'code')
        self.do(f, GYM, 'fight')
        f.finish(0, 'A')
        self.assertEqual(1, f.badge_count(0))


class Handover(Helpers, unittest.TestCase):
    def hand(self, f, i=0, balls=10):
        f.life.bags[i]['balls'] = balls
        self.do(f, 'hall_keeper', 'handover', i)
        h = f.ch4['hold'][i]
        self.assertEqual(('chasing', balls, 0), (h['state'], h['balls'], f.life.bags[i]['balls']))
        return h

    def follow(self, f, i=0):
        for k in MARKS[i]:
            self.do(f, k, 'follow', i)
        self.assertTrue(f.ch4_marks_done(i))

    def finish(self, f, outcome, host=0):
        trial = f.fights[host]
        f.finish(host, outcome)
        for i in trial.seats:
            f.close_result(i)
        return trial

    def test_hand_over_blocks_throws_fishing_and_befriend(self):
        f = field()
        self.hand(f)
        p = f.players[0]
        p.update(region=WOODS, pos=center(30, 24))
        m = f.spawn(WOODS, center(31, 24), 'umbrellow')
        m.update(down=f.now + 30, down_by=0, region=WOODS)
        f.life.bags[0]['balls'] = 3      # 托球期间在商店买的也不能用
        books = len(f.books[0])
        f.cooldown[0] = 0
        f.act(0, 'throw', m['id'])
        self.assertEqual((3, books), (f.life.bags[0]['balls'], len(f.books[0])))
        self.assertEqual(chapter4.HOLDING, f.notices[0][1])
        # 钓到的伙伴扑腾回水里（见 test_fishing）。
        f.life.cast(f, 0, WOODS, 30, 25)
        f.now = f.life.lines[0]['bite']
        f.act(0, 'reel', None)
        f.life.lines[0]['catch'] = ('common', 'wooper', 2, 5)
        sim = f.life.lines[0]['sim']
        sim.progress, sim.result = 1000, 'win'
        f.life.resolve(f, 0)
        self.assertEqual((3, books), (f.life.bags[0]['balls'], len(f.books[0])))
        self.assertFalse(f.hooked)

    def test_marks_are_per_seat_and_in_order(self):
        f = field(solo=False)
        def ids(i):
            f.players[i]['region'] = WOODS
            return {s['id'] for s in f.view(i)['trip']['spots']}
        self.assertFalse(set(ALL_MARKS) & (ids(0) | ids(1)))
        self.hand(f, 0)
        self.assertEqual({'chase_a0'}, ids(0) & set(ALL_MARKS))
        self.assertFalse(set(ALL_MARKS) & ids(1))
        self.hand(f, 1)
        self.assertEqual({'chase_b0'}, ids(1) & set(ALL_MARKS))
        # 跳着找不算：第二个记号还没出现，伪造的命令也不记。
        f.ch4_resolve(0, 'chase_a1', 'follow')
        self.assertEqual([], f.ch4['hold'][0]['marks'])
        f.ch4_resolve(0, 'chase_b0', 'follow')
        self.assertEqual([], f.ch4['hold'][0]['marks'])
        self.do(f, 'chase_a0', 'follow')
        self.assertEqual({'chase_a0', 'chase_a1'}, ids(0) & set(ALL_MARKS))
        # 两人跑的方向不一样：第一个记号不在同一个地方。
        a, b = journey.SPOTS['chase_a0'], journey.SPOTS['chase_b0']
        self.assertGreater(math.dist((a['x'], a['y']), (b['x'], b['y'])), 15)
        self.assertEqual('chase_a1', f.ch4_goal_spot(0, 'hall_keeper'))

    def test_volunteer_battle_is_starter_only_and_pays_back_once(self):
        f = field(solo=False)
        # 0 号把初始伙伴寄存进电脑箱、换了首发：自愿战照样只派初始伙伴。
        for key in ('mareep', 'sentret'):
            f.add_mon(0, dict(f.books[0][0], key=key, form=key, level=15))
        f.manage(0, ['lead', 1])
        f.manage(0, ['box', 0])
        party = [list(p) for p in f.party]
        h = self.hand(f, 0, 12)
        self.assertNotIn('volunteer', buttons(self.look(f, SWARM)))
        self.follow(f)
        self.do(f, SWARM, 'volunteer')
        v = f.invite
        self.assertEqual(SWARM, v['id'])
        # 拒绝：什么都没发生，还能再邀请。
        f.act(1, 'reply', [v['ticket'], False])
        self.assertIsNone(f.fights[0])
        self.assertEqual(('chasing', 12), (h['state'], h['balls']))
        # 过期：同样。
        self.do(f, SWARM, 'volunteer')
        f.now = f.invite['until'] + 1
        f.tick(.1)
        self.assertIsNone(f.invite)
        self.assertEqual(('chasing', 12), (h['state'], h['balls']))
        # 接受：两边都只有初始伙伴（伙伴册第 0 只），队伍本身没动。
        self.do(f, SWARM, 'volunteer')
        f.act(1, 'reply', [f.invite['ticket'], True])
        trial = f.fights[0]
        self.assertEqual({0: [0], 1: [0]}, trial.slots)
        starters = [f.books[i][0] for i in (0, 1)]
        for side, mon in zip(trial.game.spec['parties'][:2], starters):
            self.assertEqual(1, len(side))
            self.assertEqual((FAMILY[mon['key']], mon['level']), (side[0]['family'], side[0]['level']))
        self.assertEqual(party, [list(p) for p in f.party])
        # 撤退、出错：不算，球还在会馆，队伍原样，可以再来。
        for outcome in ('retreat', 'error'):
            self.finish(f, outcome)
            self.assertEqual(('chasing', 12), (h['state'], h['balls']))
            self.assertEqual(party, [list(p) for p in f.party])
            self.do(f, SWARM, 'volunteer')
            f.act(1, 'reply', [f.invite['ticket'], True])
        coins = f.life.coins[0]
        xp = f.books[0][0]['xp']
        home = {n: f.books[0][n]['xp'] for n in f.party[0]}
        f.finish(0, 'A')
        # 留在家里的队员不算跟队：不分经验，结算清单里只有初始伙伴，规则说明也照实写。
        self.assertEqual(home, {n: f.books[0][n]['xp'] for n in f.party[0]})
        self.assertEqual([0], [r['slot'] for r in f.results[0]['growth']])
        self.assertEqual(journey.STARTER_ONLY_RULE, f.results[0]['rule'])
        for i in trial.seats:
            f.close_result(i)
        self.assertEqual(('done', 0, 'victory'), (h['state'], h['balls'], h['result']))
        self.assertEqual(12, f.life.bags[0]['balls'])
        self.assertEqual(coins + chapter4.THANKS + journey.SPOTS[SWARM].get('prize', 18), f.life.coins[0])
        self.assertGreater(f.books[0][0]['xp'], xp)          # 出战的初始伙伴拿到经验
        self.assertEqual(party, [list(p) for p in f.party])
        # 1 号没托球：照样参战，但没有球可还、状态不变。
        self.assertEqual(None, f.ch4['hold'][1]['state'])
        # 再打一场、再调结算：球不会再还一次，按钮也没了。
        f.ch4_after_trial(trial, 'A')
        self.assertEqual(12, f.life.bags[0]['balls'])
        self.assertEqual([], buttons(self.look(f, SWARM)))
        self.assertEqual([], buttons(self.look(f, 'hall_keeper')))
        f.ch4_resolve(0, 'hall_keeper', 'handover')
        self.assertEqual('done', h['state'])

    def test_solo_ai_brings_its_own_starter(self):
        f = field()
        self.hand(f, 0, 5)
        self.follow(f)
        self.do(f, SWARM, 'volunteer')
        trial = f.fights[0]
        self.assertEqual([0, 1], trial.seats)
        self.assertEqual({0: [0], 1: [0]}, trial.slots)
        self.finish(f, 'draw')
        self.assertEqual(('done', 'draw'), (f.ch4['hold'][0]['state'], f.ch4['hold'][0]['result']))
        self.assertEqual(5, f.life.bags[0]['balls'])
        self.assertIn(chapter4.SWARM_RESULT['draw'], json.dumps(f.log, ensure_ascii=False))

    def test_solo_ai_starter_matches_the_player_for_this_battle_only(self):
        """评审 E5：AI 劲敌的初始伙伴这一场至少和玩家的初始伙伴同级；存下来的伙伴册不变。"""
        f = field()
        f.books[0][0]['level'] = 17
        f.books[1][0]['level'] = 6
        saved = json.dumps(f.books[1])
        self.hand(f, 0, 5)
        self.follow(f)
        self.do(f, SWARM, 'volunteer')
        side = f.fights[0].game.spec['parties'][1]
        self.assertEqual(17, side[0]['level'])
        self.assertEqual(saved, json.dumps(f.books[1]))
        f.fights[0].game.close()
        # 普通的共同挑战（不是 starter_only）不抬等级。
        g = field()
        g.books[1][0]['level'] = 6
        self.do(g, 'clocktower', 'coop')
        self.assertEqual(6, g.fights[0].member(g, 1, 0)['level'])
        g.fights[0].game.close()

    def test_a_loss_can_be_retried_and_balls_come_back_once(self):
        """评审 E5：输了不是终局。球继续保管，记号不用重找，可以再上；赢了以后才还球，而且只还一次。"""
        f = field()
        h = self.hand(f, 0, 8)
        self.follow(f)
        until = h['until']
        self.do(f, SWARM, 'volunteer')
        f.now += 100
        self.finish(f, 'B')
        self.assertEqual(('chasing', 8, 'loss'), (h['state'], h['balls'], h['result']))
        self.assertGreaterEqual(h['until'], max(until, f.now + HOLD))
        self.assertEqual(0, f.life.bags[0]['balls'])
        self.assertIn(chapter4.SWARM_RESULT['loss'], json.dumps(f.log, ensure_ascii=False))
        a = self.look(f, SWARM)
        self.assertIn('volunteer', buttons(a))
        self.assertIn('再试一次', a['text'])
        self.assertIn('还在', self.look(f, 'hall_keeper')['text'])
        self.do(f, SWARM, 'volunteer')
        trial = self.finish(f, 'A')
        self.assertEqual(('done', 0, 'victory'), (h['state'], h['balls'], h['result']))
        self.assertEqual(8, f.life.bags[0]['balls'])
        f.ch4_after_trial(trial, 'A')
        f.ch4_after_trial(trial, 'B')
        self.assertEqual(8, f.life.bags[0]['balls'])
        self.assertEqual('done', h['state'])

    def test_both_seats_chasing_both_get_their_own_balls(self):
        f = field(solo=False)
        self.hand(f, 0, 7)
        self.hand(f, 1, 9)
        self.follow(f, 0)
        # 1 号还没找完记号：照样可以被邀请进来，打完一起还球。
        self.do(f, SWARM, 'volunteer')
        f.act(1, 'reply', [f.invite['ticket'], True])
        self.finish(f, 'A')
        self.assertEqual([7, 9], [f.life.bags[i]['balls'] for i in (0, 1)])
        self.assertEqual(['done', 'done'], [h['state'] for h in f.ch4['hold']])

    def test_only_the_swarm_counts_and_only_its_host_can_start_it(self):
        f = field(solo=False)
        self.hand(f, 0)
        self.follow(f)
        # 别的对战（钟楼停摆）打完不算。
        self.do(f, 'clocktower', 'fight')
        self.finish(f, 'A')
        self.assertEqual('chasing', f.ch4['hold'][0]['state'])
        # 没托球、没找记号的人发不起自愿战。
        f.request(1, SWARM, True)
        self.assertIsNone(f.invite)
        self.assertIsNone(f.fights[1])

    def test_disconnect_mid_battle_then_error_keeps_the_hold(self):
        f = field(solo=False)
        self.hand(f, 0)
        self.follow(f)
        self.do(f, SWARM, 'volunteer')
        f.act(1, 'reply', [f.invite['ticket'], True])
        f.set_presence([False, True])
        self.assertTrue(f.fights[0].game.assist[1])
        # 打着打着保管时间到了：打完之前不过期。
        f.now = f.ch4['hold'][0]['until'] + 5
        f.tick(.1)
        self.assertEqual('chasing', f.ch4['hold'][0]['state'])
        self.finish(f, 'error')
        self.assertEqual('chasing', f.ch4['hold'][0]['state'])
        f.tick(.1)
        # 打完了，过期照常生效：球还回来，状态清空，可以重新托球。
        self.assertEqual((None, 0, 10), (f.ch4['hold'][0]['state'], f.ch4['hold'][0]['balls'], f.life.bags[0]['balls']))
        self.assertIn(chapter4.EXPIRE_NOTE, json.dumps(f.log, ensure_ascii=False))
        self.assertIn('handover', buttons(self.look(f, 'hall_keeper')))

    def test_cancel_returns_the_balls(self):
        f = field()
        self.hand(f, 0, 30)
        f.life.bags[0]['balls'] = 4
        self.do(f, 'hall_keeper', 'cancel')
        self.assertEqual((None, 0), (f.ch4['hold'][0]['state'], f.ch4['hold'][0]['balls']))
        self.assertEqual(30, f.life.bags[0]['balls'])          # 上限 30
        self.hand(f, 0, 2)


class ClockTower(Helpers, unittest.TestCase):
    def trial(self, f):
        self.do(f, 'clocktower', 'fight')
        t = f.fights[0]
        spec = t.game.spec
        boss = next(u for team in spec['parties'] for u in team if u['family'] == 'lanternwisp' and u['stage'] == 2)
        out = (spec.get('terrain', ''), spec.get('phase', ''), boss['health'])
        t.game.close()
        f.fights[0] = None
        f.players[0]['battling'] = False
        f.busy_sites.discard('clocktower')
        return out

    def test_gears_and_repair_calm_the_fight(self):
        f = field()
        terrain, phase, health = self.trial(f)
        self.assertEqual(('electric', 'electric'), (terrain, phase))
        self.assertNotIn('repair', buttons(self.look(f, 'ashore')))
        for k in GEARS:
            self.do(f, k, 'help')
        self.assertNotIn('help', buttons(self.look(f, 'clocktower')))
        self.do(f, 'ashore', 'repair')
        self.assertIn(chapter4.FIXED, f.flags)
        self.assertNotIn('repair', buttons(self.look(f, 'ashore')))
        self.do(f, 'clocktower', 'help')
        self.assertTrue(f.helped('clocktower'))
        terrain2, phase2, health2 = self.trial(f)
        self.assertEqual(('', 'neutral'), (terrain2, phase2))
        self.assertAlmostEqual(health * .75, health2)


class Ashore(Helpers, unittest.TestCase):
    def test_rescue_badge_beat_needs_the_lighthouse_and_names_nobody(self):
        f = field(solo=False)
        self.assertEqual([], buttons(self.look(f, 'ashore')))
        f.seen[0]['lamplight'] = 'done'
        a = self.look(f, 'ashore')
        self.assertIn('badge', buttons(a))
        self.assertEqual([], buttons(self.look(f, 'ashore', 1)))
        self.do(f, 'ashore', 'badge')
        self.assertEqual([True, False], f.ch4['rescue'])
        self.assertNotIn('badge', buttons(self.look(f, 'ashore')))
        self.assertIn(chapter4.RESCUE_DONE, self.look(f, 'ashore')['text'])


class Faceless(Helpers, unittest.TestCase):
    def test_only_in_fog_or_at_night_and_only_watched(self):
        f = field(solo=False)
        f.now, f.sky = 0, '晴'
        f.life.offset = 12 * 20
        self.assertIsNone(f.ch4_face_now())
        self.assertFalse(any(f.visible_spot(journey.SPOTS[k]) for k in FACELESS))
        f.sky = '薄雾'
        k = f.ch4_face_now()
        self.assertIn(k, FACELESS)
        self.assertEqual([k], [x for x in FACELESS if f.visible_spot(journey.SPOTS[x])])
        a = self.look(f, k)
        self.assertEqual(['watch'], buttons(a))
        self.assertEqual('faceless', a['form'])
        self.do(f, k, 'watch')
        f.players[0]['region'] = journey.SPOTS[k]['z']
        self.assertNotIn(k, {s['id'] for s in f.view(0)['trip']['spots']})
        f.players[1]['region'] = journey.SPOTS[k]['z']
        self.assertIn(k, {s['id'] for s in f.view(1)['trip']['spots']})
        # 换一天换一个地方。
        f.life.offset += 24 * 20
        self.assertNotEqual(k, f.ch4_face_now())
        # 它不是挑战对象：不在任何对战地点里。
        self.assertFalse(any(s['form'] == 'faceless' and s['kind'] != 'story' for s in journey.SPOTS.values()))


class Story(Helpers, unittest.TestCase):
    def test_goals_and_roster(self):
        self.assertEqual([GYM, 'hall_keeper', 'clocktower', 'roster', 'ashore'], GOALS)
        self.assertTrue(set(GOALS) <= set(journey.SPOTS))
        f = field()
        f.players[0].update(region=HARBOR, pos=center(32, 24))
        self.assertEqual(GYM, f.view(0)['goal']['id'])
        a = self.look(f, 'roster')
        self.assertEqual([], buttons(a))
        self.assertIn('认不出训练家', a['text'])
        self.assertNotIn('roster', f.ch4_goals(0))


class Saves(Helpers, unittest.TestCase):
    def room(self, folder):
        r = Room()
        r.path = Path(folder) / 'CH4STORY.gz'
        r.tokens = ['Alice', 'Bob']
        g = r.game
        for i in (0, 1):
            g.act(i, dict(rev=g.revision, action='ok', value=dict(name='小' + str(i), look=i)))
        for i in (0, 1):
            g.choose(i, [i])
        return r

    def restored(self, r):
        back = Room()
        back.path = r.path
        self.assertTrue(saves.restore(back, 'Alice'))
        return back.game.field

    def write(self, r, raw):
        r.path.write_bytes(gzip.compress(json.dumps(raw).encode()))

    def test_round_trip_and_bad_data(self):
        with tempfile.TemporaryDirectory() as folder:
            r = self.room(folder)
            f = r.game.field
            f.now = 1000.0
            f.ch4['hold'][0].update(state='chasing', balls=11, until=1500.0, marks=['chase_a0'])
            f.ch4['hold'][1].update(state='done', result='loss')
            f.ch4['code'] = [True, False]
            f.ch4['rescue'] = [False, True]
            f.ch4['faceless'] = [5, 1]
            saves.checkpoint(r)
            raw = json.loads(gzip.decompress(r.path.read_bytes()))
            self.assertEqual(2, raw['version'])
            back = self.restored(r)
            self.assertEqual(f.ch4, back.ch4)
            # 保管期限：太大截到「现在 + HOLD」，无穷大、负数、不是数字都重新给满一段。
            for bad, want in ((1e15, 1000.0 + HOLD), (math.inf, 1000.0 + HOLD), (-5, 1000.0 + HOLD),
                              ('soon', 1000.0 + HOLD), (True, 1000.0 + HOLD), (1200.0, 1200.0)):
                raw['chapter4']['hold'][0]['until'] = bad
                self.write(r, raw)
                self.assertEqual(want, self.restored(r).ch4['hold'][0]['until'], bad)
            # 坏数据逐项丢回默认值：球数截到 0–30，记号只认本座位按顺序的前缀，状态不认识就清空。
            raw['chapter4'] = {'hold': [dict(state='chasing', balls=150, until=1100.0, marks=['chase_a1', 'chase_a0']),
                                        dict(state='odd', balls='x', marks='y')],
                               'code': ['yes', True], 'rescue': 3, 'faceless': [9, -1, 2]}
            self.write(r, raw)
            back = self.restored(r).ch4
            self.assertEqual(dict(state='chasing', balls=chapter4.MAX_HELD, until=1100.0, marks=[], result=None), back['hold'][0])
            self.assertEqual(chapter4.fresh_hold(), back['hold'][1])
            self.assertEqual([False, True], back['code'])
            self.assertEqual([False, False], back['rescue'])
            self.assertEqual([0, 0], back['faceless'])
            # 别的座位的记号不算；done 却还留着球（改坏的存档）：下一帧直接还回去。
            raw['chapter4'] = {'hold': [dict(state='chasing', balls=3, until=1100.0, marks=['chase_b0']),
                                        dict(state='done', balls=6, result='victory')]}
            self.write(r, raw)
            g = self.restored(r)
            self.assertEqual([], g.ch4['hold'][0]['marks'])
            bag = g.life.bags[1]['balls']
            g.tick(.1)
            self.assertEqual((0, bag + 6), (g.ch4['hold'][1]['balls'], g.life.bags[1]['balls']))
            # 旧存档（第四章之前写的）没有 chapter4：读成初始状态。
            raw.pop('chapter4')
            self.write(r, raw)
            self.assertEqual(fresh_state(), self.restored(r).ch4)
            raw['chapter4'] = 'garbage'
            self.write(r, raw)
            self.assertEqual(fresh_state(), self.restored(r).ch4)


class NothingEscapes(Helpers, unittest.TestCase):
    def test_tick_act_view_survive_bad_state(self):
        f = field(solo=False)
        f.seen[0]['lamplight'] = 'done'
        f.sky = '薄雾'
        for k in GEARS:
            f.flags[k] = 'x'
        calls = []
        real = f._ch4_resolve

        def spy(i, key, cmd):
            calls.append((key, cmd))
            return real(i, key, cmd)
        with patch.object(f, '_ch4_resolve', side_effect=spy):
            f.life.bags[0]['balls'] = 4
            self.do(f, 'hall_keeper', 'handover')
            # 站到每个剧情地点上，按面板里真有的按钮（真的走进 _ch4_resolve）。
            for k in sorted(STORY) + [GYM]:
                if not f.visible_spot(journey.SPOTS[k]) or not f.ch4_seat_visible(0, k):
                    continue
                a = self.look(f, k)
                for cmd, _ in a['buttons']:
                    if cmd in ('fight', 'coop', 'recommend'):
                        continue
                    f.panel[0] = None
                    self.look(f, k)
                    f.act(0, 'resolve', [f.panel[0][1], cmd])
                    f.invite = None
                    if f.fights[0]:
                        f.finish(0, 'retreat')
            acted = {k for k, _ in calls}
            for k in sorted(STORY) + [GYM]:
                for cmd in ('handover', 'cancel', 'follow', 'volunteer', 'repair', 'badge', 'watch', 'code',
                            'bogus', None, 3, [1], {'x': 1}):
                    f.ch4_resolve(0, k, cmd)
                    f.ch4_resolve(1, k, cmd)
                    f.invite = None
                    for i in (0, 1):
                        if f.fights[i]:
                            f.finish(i, 'retreat')
        self.assertTrue({'hall_keeper', 'chase_a0', 'chase_a1', 'ashore', GYM} <= acted, acted)
        self.assertTrue(any(cmd in (None, 3, 'bogus') for _, cmd in calls))
        for k in sorted(STORY | {GYM, 'clocktower', *GEARS}):
            f.act(0, 'site', k)
            f.view(0)
        for broken in (None, 5, {'hold': None}, {'hold': [None, 'x']}, {'code': 'x'},
                       {'hold': [dict(state='chasing', balls=-4, until='x', marks=3, result='z')] * 2,
                        'faceless': 'x', 'rescue': [1, 2]}):
            f.ch4 = broken
            f.tick(.1)
            f.view(0)
            f.view(1)
            f.ch4_after_trial(type('T', (), dict(site=journey.SPOTS[SWARM], seats=[0, 1]))(), 'A')
            self.assertIsInstance(f.ch4, dict)
        f.ch4 = {'hold': [dict(state='chasing', balls=-4, until=math.nan, marks=[], result=None)] * 2}
        f.tick(.1)
        self.assertTrue(all(0 <= h['balls'] <= 30 for h in f.ch4['hold']))
        self.assertIsNot(f.ch4['hold'][0], f.ch4['hold'][1])


class ReviewE1Softlock(Helpers, unittest.TestCase):
    """评审 E1：两枚齿轮都找到、钟还没修、道馆已赢、托球已结束时，路牌指向霸主的下一步。
    原来下一步是一个 flag（不是地点），view() 抛 KeyError，整个房间的广播停掉。"""

    def state(self, solo):
        f = field(solo=solo)
        for i in (0, 1):
            win(f, i, GYM)
            f.ch4['code'][i] = True
            f.ch4['hold'][i].update(state='done', result='victory')
            f.seen[i]['hall_keeper'] = f.seen[i]['roster'] = '看过'
        for k in GEARS:
            f.flags[k] = 'x'
        return f

    def test_view_in_every_chapter_four_zone_and_room(self):
        for solo in (True, False):
            f = self.state(solo)
            for rid in ZONE_IDS + ROOM_IDS:
                for i in (0, 1):
                    f.players[i].update(region=Z(rid), pos=center(5, 7) if rid.startswith('room.') else center(32, 24))
                    v = f.view(i)
                    self.assertEqual('ashore', v['goal']['id'], (rid, i))
            # 修好以后路牌指回钟楼。
            self.do(f, 'ashore', 'repair')
            f.players[0].update(region=CLOCK, pos=center(32, 24))
            self.assertEqual('clocktower', f.view(0)['goal']['id'])

    def test_every_steps_entry_is_a_spot(self):
        for boss, steps in journey.STEPS.items():
            self.assertIn(boss, journey.SPOTS, boss)
            for n in steps:
                self.assertIn(n, journey.SPOTS, (boss, n))

    def test_broadcast_survives_a_broken_view(self):
        """一个座位的 view 抛异常时记日志，另一个座位照常收到更新。"""
        import asyncio
        from rooms import room as rooms

        class Client:
            def __init__(self):
                self.sent = []
                self.closed = False

            async def send_json(self, obj):
                self.sent.append(obj)

            async def close(self):
                self.closed = True
        r = rooms.Room()
        a, b = Client(), Client()
        r.clients = [a, b]
        calls = []

        def view(i):
            calls.append(i)
            if i == 0:
                raise KeyError('clock_fix')
            return dict(kind='lobby')
        with patch.object(r, 'connected', return_value=[True, True]), patch.object(r.game, 'view', side_effect=view), \
                self.assertLogs(level='ERROR'):
            asyncio.run(r.broadcast())
        self.assertEqual([0, 1], calls)
        self.assertEqual([], a.sent)
        self.assertEqual(1, len(b.sent))
        self.assertFalse(a.closed)
        # 持续出错时同一错误一分钟内只记一次完整堆栈（评审 E7）；过了间隔再记。
        with patch.object(r, 'connected', return_value=[True, True]), patch.object(r.game, 'view', side_effect=view), \
                patch('rooms.room.logging.exception') as log:
            for _ in range(20):
                asyncio.run(r.broadcast())
            self.assertEqual(0, log.call_count)
            r._view_errors = {k: v - rooms.VIEW_ERROR_EVERY for k, v in r._view_errors.items()}
            asyncio.run(r.broadcast())
            self.assertEqual(1, log.call_count)
        self.assertEqual(21, len(b.sent) - 1)
        # 消息每次不同（带编号）也按出错位置去重，表不会无限长（评审 E7 第三轮）。
        n = [0]

        def varying(i):
            n[0] += 1
            raise KeyError(f'spot_{n[0]}')
        r2 = rooms.Room()
        r2.clients = [Client(), Client()]
        with patch.object(r2, 'connected', return_value=[True, True]), patch.object(r2.game, 'view', side_effect=varying), \
                patch('rooms.room.logging.exception') as log:
            for _ in range(500):
                asyncio.run(r2.broadcast())
        self.assertEqual(2, log.call_count)
        self.assertLessEqual(len(r2._view_errors), rooms.VIEW_ERROR_KEYS)
        self.assertEqual(2, len(r2._view_errors))


class ReviewE2Balls(Helpers, unittest.TestCase):
    """评审 E2：托球期间得到的球不能在取回时被背包上限截掉。"""

    def test_shop_refuses_balls_while_holding(self):
        from activities.life import GOODS
        f = field()
        f.life.bags[0]['balls'] = 25
        self.do(f, 'hall_keeper', 'handover')
        n = next(iter(GOODS))
        f.players[0].update(region=n + OUTDOORS, pos=center(5, 3))
        f.life.speak(f, 0, n, True)
        panel = f.life.talk[0]
        slot = next(k for k, g in enumerate(GOODS[n]) if g[0] == 'balls')
        coins = f.life.coins[0]
        f.act(0, 'buy', [panel['id'], slot])
        self.assertEqual((0, coins), (f.life.bags[0]['balls'], f.life.coins[0]))
        self.assertEqual(chapter4.SHOP_HOLDING, f.life.talk[0]['message'])
        # 取回以后照常能买。
        self.do(f, 'hall_keeper', 'cancel')
        f.players[0].update(region=n + OUTDOORS, pos=center(5, 3))
        f.life.coins[0] = 100
        f.life.bags[0]['balls'] = 20
        f.life.speak(f, 0, n, True)
        f.act(0, 'buy', [f.life.talk[0]['id'], slot])
        self.assertGreater(f.life.bags[0]['balls'], 20)

    def test_gains_during_the_hold_are_deferred_not_dropped(self):
        f = field()
        f.life.bags[0]['balls'] = 25
        self.do(f, 'hall_keeper', 'handover')
        # 芦苇、灯塔谢礼、角落补给：都先寄到会馆。
        self.assertTrue(f.ch4_gain_balls(0, 3))
        f.give_cache(0, ['balls', 2])
        self.assertEqual((0, 30), (f.life.bags[0]['balls'], f.ch4['hold'][0]['balls']))
        self.assertIn(chapter4.HELD_GAIN.format(n=2), f.notices[0][1])
        coins = f.life.coins[0]
        self.do(f, 'hall_keeper', 'cancel')
        self.assertEqual((30, coins), (f.life.bags[0]['balls'], f.life.coins[0]))
        self.assertFalse(f.ch4_gain_balls(0, 3))

    def test_return_converts_overflow_to_coins(self):
        f = field()
        f.life.bags[0]['balls'] = 25
        self.do(f, 'hall_keeper', 'handover')
        f.ch4_gain_balls(0, 10)
        f.life.bags[0]['balls'] = 4          # 比如上一章留下的、存档改过的
        coins = f.life.coins[0]
        self.do(f, 'hall_keeper', 'cancel')
        self.assertEqual(30, f.life.bags[0]['balls'])
        self.assertEqual(coins + 9 * chapter4.BALL_PRICE, f.life.coins[0])

    def test_wild_win_does_not_refill_while_holding(self):
        f = field()
        self.do(f, 'hall_keeper', 'handover')
        p = f.players[0]
        p.update(region=WOODS, pos=center(30, 24))
        m = f.spawn(WOODS, center(31, 24), 'umbrellow')
        f.cooldown[0] = 0
        f.act(0, 'challenge', m['id'])
        self.assertIsNotNone(f.fights[0])
        f.finish(0, 'victory')
        self.assertIsNone(f.fights[0])
        self.assertEqual(0, f.life.bags[0]['balls'])
        # 没在托球：打赢以后照常送一个保底球。
        g = field()
        g.life.bags[0]['balls'] = 0
        g.players[0].update(region=WOODS, pos=center(30, 24))
        m = g.spawn(WOODS, center(31, 24), 'umbrellow')
        g.cooldown[0] = 0
        g.act(0, 'challenge', m['id'])
        g.finish(0, 'victory')
        self.assertEqual(1, g.life.bags[0]['balls'])


class ReviewE3E4Invites(Helpers, unittest.TestCase):
    def test_partner_needs_the_code_for_the_gym(self):
        """评审 E3：好友没答应雾港规矩，不能跟着拿第 6 枚徽章（发邀请、接受邀请两头都查）。"""
        f = field(solo=False)
        cleared_gym_staff(f,GYM)
        self.do(f, GYM, 'code')
        self.do(f, GYM, 'coop')
        self.assertIsNone(f.invite)
        self.assertIsNone(f.fights[0])
        # 发邀请时好友答应过，接受前状态被改回去：接受也被挡。
        f.ch4['code'][1] = True
        self.do(f, GYM, 'coop')
        v = f.invite
        self.assertEqual(GYM, v['id'])
        f.ch4['code'][1] = False
        f.act(1, 'reply', [v['ticket'], True])
        self.assertIsNone(f.fights[0])
        self.assertNotEqual('胜利', f.seen[1].get(GYM))
        # 两人都答应了：照常开打，两人都拿徽章。
        self.do(f, GYM, 'code', 1)
        self.do(f, GYM, 'coop')
        f.act(1, 'reply', [f.invite['ticket'], True])
        self.assertIsInstance(f.fights[0], Trial)
        f.finish(0, 'A')
        self.assertEqual(['胜利', '胜利'], [f.seen[i].get(GYM) for i in (0, 1)])
        # 精英、钟楼的共同挑战不需要规矩。
        g = field(solo=False)
        self.do(g, 'clocktower', 'coop')
        self.assertEqual('clocktower', g.invite['id'])

    def test_solo_gym_coop_still_works(self):
        f = field()
        cleared_gym_staff(f,GYM)
        self.do(f, GYM, 'code')
        self.do(f, GYM, 'coop')
        self.assertEqual([0, 1], f.fights[0].seats)

    def test_swarm_invite_dies_with_the_hold(self):
        """评审 E4：发起人的托球结束（取消 / 过期）后，等着的自愿战邀请作废，接受也开不了。"""
        f = field(solo=False)
        f.life.bags[0]['balls'] = 5
        self.do(f, 'hall_keeper', 'handover')
        for k in MARKS[0]:
            self.do(f, k, 'follow')
        self.do(f, SWARM, 'volunteer')
        v = f.invite
        self.do(f, 'hall_keeper', 'cancel')
        self.assertIsNone(f.invite)
        f.act(1, 'reply', [v['ticket'], True])
        self.assertIsNone(f.fights[0])
        # 过期也一样；就算邀请还挂着（比如旧版本留下的），接受时再查一遍。
        self.do(f, 'hall_keeper', 'handover')
        for k in MARKS[0]:
            self.do(f, k, 'follow')
        self.do(f, SWARM, 'volunteer')
        v = dict(f.invite)
        f.now = f.ch4['hold'][0]['until'] + 1
        f.tick(.1)
        self.assertIsNone(f.invite)
        v['until'] = f.now + 30
        f.invite = v
        f.act(1, 'reply', [v['ticket'], True])
        self.assertIsNone(f.fights[0])
        self.assertNotEqual('胜利', f.seen[0].get(SWARM))


class Text(Helpers, unittest.TestCase):
    """验收：第四章的任何文案、存档字段和给客户端的数据都不出现「白川」，也不出现「实验」「十年」。"""

    def texts(self):
        out = [(Path(__file__).parents[1] / 'server/stories/chapter4.py').read_text()]
        for name in dir(chapter4):
            v = getattr(chapter4, name)
            if isinstance(v, (str, dict, tuple, set)) and name.isupper():
                out.append(json.dumps(sorted(v) if isinstance(v, set) else v, ensure_ascii=False))
        for k in CH4_KEYS:
            out.append(json.dumps(journey.SPOTS[k], ensure_ascii=False))
            for table in (journey.CLUES, journey.AFTER, journey.DETAIL, journey.TRAIL_TEXT, journey.LEGENDS):
                if k in table:
                    out.append(json.dumps(table[k], ensure_ascii=False))
        for z in NEW:
            out.append(json.dumps({k: v for k, v in ZONES[z].items() if isinstance(v, (str, list, tuple, dict))},
                                  ensure_ascii=False))
            out.append(json.dumps(WORLD['looks'][z], ensure_ascii=False))
        for row in ROOM_TABLE:
            if row[0] in ROOM_IDS:
                out.append(json.dumps(row, ensure_ascii=False))
                out.append(json.dumps(FURNITURE[ROOM_TABLE.index(row)], ensure_ascii=False))
        for path in ('data/i18n/chapter4.json', 'data/chapter4/creatures.json', 'adventure/tools/art_gen/chapter4.py',
                     'adventure/tools/art_gen/chapter4_pack.py'):
            out.append((ROOT / path).read_text())
        return out

    def played(self):
        """走一遍第四章（托球、记号、自愿战、齿轮、阿岸、目击），收集存档和客户端看到的全部数据。"""
        f = field(solo=False)
        f.seen[0]['lamplight'] = 'done'
        f.sky = '薄雾'
        f.life.bags[0]['balls'] = 6
        self.do(f, 'hall_keeper', 'handover')
        views = [json.dumps(f.view(0), ensure_ascii=False)]
        for k in MARKS[0]:
            self.do(f, k, 'follow')
            views.append(json.dumps(f.view(0), ensure_ascii=False))
        self.do(f, SWARM, 'volunteer')
        f.act(1, 'reply', [f.invite['ticket'], True])
        views.append(json.dumps(f.view(0), ensure_ascii=False))
        f.finish(0, 'A')
        views.append(json.dumps(f.view(0), ensure_ascii=False))
        f.close_result(0)
        f.close_result(1)
        self.do(f, 'ashore', 'badge')
        for k in FACELESS:
            if f.visible_spot(journey.SPOTS[k]):
                self.do(f, k, 'watch')
        for z in NEW:
            f.players[0].update(region=z, pos=center(32, 24))
            views.append(json.dumps(f.view(0), ensure_ascii=False))
        views.append(json.dumps(f.ch4_state(), ensure_ascii=False))
        views.append(json.dumps(f.log, ensure_ascii=False))
        return views

    def test_rescue_beat_after_a_real_lighthouse_ending(self):
        """评审 E6：真的走完第一章灯塔的结局（日志里有第一章自己的那句），再去修船坊。
        第四章这之后写出的日志、提示、面板文字都不出现禁用词，也不暗示徽章背面刻的字、不说两枚一样。"""
        f = field()
        tide = Z('tide_town')
        f.finds[0].update(journey.LAMP_ROOMS)
        f.life.offset = 18 * 20 - f.now
        s = journey.SPOTS['lamplight']
        f.players[0].update(region=tide, pos=center(s['x'], s['y']))
        f.panel[0] = None
        f.act(0, 'site', 'lamplight')
        a = f.view(0)['trip']['point']
        self.assertEqual(['stay'], buttons(a))
        f.act(0, 'resolve', [a['ticket'], 'stay'])
        self.assertEqual('done', f.seen[0]['lamplight'])
        start = len(f.log[0])
        seen = []
        a = self.look(f, 'ashore')
        seen.append(a['text'])
        self.assertIn('badge', buttons(a))
        self.do(f, 'ashore', 'badge')
        seen.append(f.notices[0][1])
        seen.append(self.look(f, 'ashore')['text'])
        seen += f.log[0][start:]
        # 客户端视图里除了整本日志（里面有第一章自己的那句）以外的部分。
        trip = dict(f.view(0)['trip'])
        self.assertIn(journey.LAMP_END, trip.pop('log')[start - 1 if start else 0:][0] + journey.LAMP_END)
        seen.append(json.dumps(trip, ensure_ascii=False))
        joined = '\n'.join(seen)
        self.assertIn(chapter4.RESCUE_LOG, joined)
        for word in FORBIDDEN + ('背面', '刻', '一模一样', '两枚', '名字'):
            self.assertNotIn(word, joined, word)
        furniture = json.dumps(FURNITURE[[r[0] for r in ROOM_TABLE].index('room.shipwright')], ensure_ascii=False)
        self.assertNotIn('徽章', furniture)

    def test_ashore_text_matches_where_he_stands(self):
        # 评审 W1：阿岸挪到了工具墙下，离船台 4 格以上；文字不能再说他「正在给小渔船补船底」。
        s = journey.SPOTS['ashore']
        room = FURNITURE[[r[0] for r in ROOM_TABLE].index('room.shipwright')]
        box = {name: (x, y, w, h) for name, x, y, w, h, _ in room}
        def gap(name):
            x, y, w, h = box[name]
            return max(x - s['x'], s['x'] - (x + w - 1), 0) + max(y - s['y'], s['y'] - (y + h - 1), 0)
        self.assertLessEqual(gap('工具墙'), 2)
        self.assertGreater(gap('船台'), 2)
        self.assertIn('工具墙', chapter4.ASHORE)
        self.assertNotIn('正在给一条小渔船补船底', chapter4.ASHORE)

    def test_web_client_has_no_forbidden_words(self):
        for path in sorted((Path(__file__).parents[1] / 'web').glob('*.js')):
            # 「实验台」是第一章研究所的家具名，不是剧情文字。
            text = path.read_text(encoding='utf-8').replace('实验台', '')
            for word in FORBIDDEN:
                self.assertNotIn(word, text, (path.name, word))

    def test_no_forbidden_words(self):
        texts = self.texts() + self.played()
        self.assertGreater(len(texts), 40)
        joined = '\n'.join(texts)
        self.assertIn('阿岸', joined)
        self.assertIn('雾见', joined)
        for word in FORBIDDEN:
            self.assertNotIn(word, joined)


if __name__ == '__main__':
    unittest.main()
