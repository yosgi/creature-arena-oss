"""第五章的世界：三片区域挂在铁道旁荒地东边（钟楼区接入后多一条雷雨栈桥）、峡谷道馆、A / B 两条线按人隔离、
第三次劲敌战（rival3 标记）、编号 07（打赢或拉闸）、基地出事和小满的蛋、鸣霆的雷雨窗口、存档往返和坏数据、
所有入口不抛异常、文案不碰白川和十年、不写实验的失控经过。"""
import gzip
import json
import math
import tempfile
import unittest
from collections import deque
from pathlib import Path
from unittest.mock import patch

import chapter5
import journey
import saves
from chapter5 import A_CLUES, B_CLUES, BOSS, CLUES, GOALS, GYM, LEGEND, STORY, fresh_state
from regions import (FURNITURE, GATES, MAPS, NAMES, OUTDOORS, REGION_INDEX, ROOM_TABLE, ROOMS, SITES, ZONES, Z, center,
                     clear, route, zone_grid)
from rooms import Room
from skills import BY_ZONE
from test_chapter1_world import Helpers, field, worst
from trials import Trial
from wild import WORLD

ROOT = Path(__file__).resolve().parents[2]
ZONE_IDS = ('thunder_gorge', 'cliff_wind', 'lab_yard')
GORGE, CLIFF, LAB = (Z(z) for z in ZONE_IDS)
NEW = (GORGE, CLIFF, LAB)
ROOM_IDS = ('room.gorge_gym', 'room.lab_main', 'room.lab_archive')
CH5_KEYS = {k for k, s in journey.SPOTS.items()
            if (s['z'] if s['z'] < OUTDOORS else ROOMS[s['z'] - OUTDOORS][0]) in NEW}
# 第五章可以说「实验」「失踪」；不能出现白川、十年，也不写实验怎么出的事。
FORBIDDEN = ('白川', '十年', '失控', '事故', '爆炸')


def win(f, i, *keys):
    for k in keys:
        f.seen[i][k] = '胜利'


def collect(f, i, clues):
    for k in clues:
        f.ch5_take(i, k)


class Layout(unittest.TestCase):
    def test_ids_shape_and_rooms(self):
        self.assertEqual(['雷鸣峡谷', '断崖风道', '废弃研究所外院'], [NAMES[z] for z in NEW])
        for z in NEW:
            self.assertEqual(5, ZONES[z]['chapter'])
            rows = MAPS[z]['rows']
            self.assertEqual((64, 48), (len(rows[0]), len(rows)))
            self.assertGreaterEqual(sum(g['kind'] == 'gate' for g in GATES[z]), 2, NAMES[z])
            self.assertTrue(SITES[z])
            # 雷公（storm 属性）不在这三片轮换：峡谷的雷雨是鸣霆的。
            self.assertFalse(ZONES[z].get('storm'))
        for rid, home in zip(ROOM_IDS, (GORGE, LAB, LAB)):
            self.assertIn(rid, WORLD['regionIds'])
            self.assertEqual(home, ROOMS[Z(rid) - OUTDOORS][0])
        grids = [zone_grid(z) for z in range(OUTDOORS)]
        self.assertEqual(len(grids), len(set(grids)))
        self.assertEqual([(4, -1), (5, -1), (5, -2)], [zone_grid(z) for z in NEW])

    def test_planned_connections(self):
        links = {(NAMES[a], NAMES[g['to']], g['name']) for a in range(OUTDOORS) for g in GATES[a] if g['kind'] == 'gate'}
        for row in [('铁道旁荒地', '雷鸣峡谷', '荒地东坡'), ('雷鸣峡谷', '断崖风道', '断崖铁索桥'),
                    ('废弃研究所外院', '断崖风道', '研究所坡道'), ('废弃研究所外院', '雷鸣峡谷', '旧电缆沟')]:
            self.assertIn(row, links)
            self.assertIn((row[1], row[0], row[2]), links)
        east = lambda a, b: zone_grid(a)[0] > zone_grid(b)[0]
        north = lambda a, b: zone_grid(a)[1] < zone_grid(b)[1]
        self.assertTrue(east(GORGE, Z('railside_waste')))
        self.assertTrue(east(CLIFF, GORGE))
        self.assertTrue(north(LAB, CLIFF))

    @unittest.skipUnless('clock_district' in REGION_INDEX, '第四章的钟楼区还没合进来')
    def test_storm_pier_to_the_clock_district(self):
        """第四章合并以后：峡谷南口的雷雨栈桥接钟楼区北口，钟楼区在峡谷正南。"""
        clock = Z('clock_district')
        south = [g for g in GATES[GORGE] if g['to'] == clock]
        self.assertEqual(['雷雨栈桥'], [g['name'] for g in south])
        self.assertEqual((32, 41), (south[0]['x'], south[0]['y']))
        self.assertIn('雷雨栈桥', [g['name'] for g in GATES[clock] if g['to'] == GORGE])
        self.assertEqual(zone_grid(GORGE)[0], zone_grid(clock)[0])
        self.assertLess(zone_grid(GORGE)[1], zone_grid(clock)[1])

    def test_storm_pier_waits_for_chapter_four(self):
        if 'clock_district' in REGION_INDEX:
            self.skipTest('钟楼区已经合进来，上一条测试接手')
        self.assertNotIn('雷雨栈桥', [g['name'] for z in range(OUTDOORS) for g in GATES[z]])

    def test_looks_from_the_server(self):
        music = [WORLD['looks'][z]['music'] for z in NEW]
        self.assertEqual([dict(family='mountain', variant='thunder'), dict(family='mountain', variant='gale'),
                          dict(family='cave', variant='industrial')], music)
        audio = (Path(__file__).parent / 'web/audio.js').read_text()
        places = (Path(__file__).parent / 'web/places.js').read_text()
        life = (Path(__file__).parent / 'web/life.js').read_text()
        # 都是现有家族的变体（audio.js 的 VARIANTS），不是新的配乐引擎。
        for v in ('thunder:', 'gale:', 'industrial:'):
            self.assertIn(v, audio)
        for rid in ROOM_IDS:
            self.assertIn(rid, places)
            self.assertIn(rid, life)


class Routes(unittest.TestCase):
    """开放世界：从潮汐镇不经过第一、三章也能走到三片新区域，障碍全在也走得通。"""

    def test_reachable_from_home(self):
        start = Z('tide_town')
        seen, todo = {start}, deque([start])
        while todo:
            z = todo.popleft()
            for g in GATES[z]:
                to = g['to']
                if to < OUTDOORS and to not in seen and ZONES[to].get('chapter') in (None, 2, 5):
                    seen.add(to)
                    todo.append(to)
        self.assertTrue(set(NEW) <= seen)
        for z in NEW:
            ins = [a for a in range(OUTDOORS) for g in GATES[a] if g['to'] == z]
            self.assertGreaterEqual(len(ins), 2, NAMES[z])

    def test_every_gate_and_spot_walkable_with_all_obstacles(self):
        for z in NEW + (Z('railside_waste'),):
            for g in GATES[z]:
                if g['to'] >= OUTDOORS:
                    continue
                self.assertTrue(clear(center(*g['landing']), g['to']))
            first = GATES[z][0]
            for g in GATES[z][1:]:
                self.assertTrue(route(center(first['x'], first['y']), center(g['x'], g['y']), z, travel=True,
                                      blocked=worst(z)), (NAMES[z], first['name'], g['name']))
        for k in CH5_KEYS:
            s = journey.SPOTS[k]
            if s['z'] < OUTDOORS:
                g = GATES[s['z']][0]
                self.assertTrue(route(center(g['x'], g['y']), center(s['x'], s['y']), s['z'], True,
                                      blocked=worst(s['z'])), k)
                for x, y in journey.TRAILS.get(k, ()):
                    self.assertTrue(route(center(g['x'], g['y']), center(x, y), s['z'], True, blocked=worst(s['z'])), k)
            else:
                self.assertTrue(route(center(5, 7), center(s['x'], s['y']), s['z'], True), k)

    def test_skill_corners_stay_optional(self):
        for z in NEW:
            self.assertTrue(1 <= len(BY_ZONE[z]) <= 3, NAMES[z])
            for o in BY_ZONE[z]:
                self.assertIn(o['purpose'], ('cache', 'habitat'))
                self.assertGreater(o['id'], 36)


class Gym(Helpers, unittest.TestCase):
    def test_badge_seven_and_levels(self):
        s = journey.SPOTS[GYM]
        self.assertEqual(('峡谷徽章', 22, 'electric'), (s['badge'], s['level'], s['terrain']))
        self.assertIn(s['bench_level'], (20, 21))
        f = field()
        win(f, 0, 'tide', 'wind', 'maple', 'sandstone', 'deepwood')
        f.seen[0]['ch4_gym_stub'] = '胜利'
        self.do(f, GYM, 'fight')
        self.assertIsInstance(f.fights[0], Trial)
        self.assertEqual('electric', f.fights[0].game.spec['terrain'])
        f.finish(0, 'A')
        f.close_result(0)
        self.assertEqual(6, f.badge_count(0))
        self.assertIn('峡谷徽章', f.view(0)['trip']['badges'])
        # 再赢一次不重复发徽章、首胜金币。
        coins = f.life.coins[0]
        self.do(f, GYM, 'fight')
        f.finish(0, 'A')
        self.assertEqual(6, f.badge_count(0))
        self.assertEqual(coins + 4, f.life.coins[0])

    def test_early_arrival_is_hard_but_works(self):
        """零徽章也能挑战（等级上限 10 对 Lv22），不报错；属性倍率在裁判接受的范围里。"""
        from growth import stat_multiplier
        f = field()
        self.do(f, GYM, 'fight')
        t = f.fights[0]
        for team in t.game.spec['parties']:
            for u in team:
                self.assertLessEqual(u['mult'], 1.48)
        f.finish(0, 'B')
        self.assertEqual(0, f.badge_count(0))
        self.assertLessEqual(stat_multiplier(24), 1.48)

    def test_leader_talks_before_and_after(self):
        f = field()
        self.assertEqual(chapter5.LAN['before'], self.look(f, 'lan')['text'])
        win(f, 0, GYM)
        self.assertEqual(chapter5.LAN['after'], self.look(f, 'lan')['text'])


class Lines(Helpers, unittest.TestCase):
    def test_clues_are_per_seat_and_not_shared(self):
        f = field(solo=False)
        for k in A_CLUES:
            self.do(f, k, 'take', 0)
            self.assertEqual([], self.look(f, k, 0)['buttons'])
        for k in B_CLUES:
            self.do(f, k, 'take', 1)
        self.assertEqual([list(A_CLUES), list(B_CLUES)], f.ch5['evidence'])
        self.assertTrue(f.ch5_a_done(0) and not f.ch5_b_done(0))
        self.assertTrue(f.ch5_b_done(1) and not f.ch5_a_done(1))
        self.assertTrue(f.ch5_lines_done())
        # 证据不写成 seen 里的 evidence: 记录：手记的「分享线索」带不走任何一条。
        for i in (0, 1):
            self.assertFalse(any(k.startswith('evidence:') for k in f.seen[i]))
            self.assertEqual('', f.last_clue(i))
            before = json.dumps(f.log[1 - i], ensure_ascii=False)
            f.act(i, 'share', None)
            self.assertNotIn('shared', f.seen[1 - i])
            after = json.dumps(f.log[1 - i], ensure_ascii=False)
            self.assertEqual(before, after)
            self.assertEqual('', f.view(1 - i)['trip']['clue'])
        # 双击、重放都不会重复记。
        f.act(0, 'resolve', [1, 'take'])
        f.ch5_resolve(0, 'a_nest', 'take')
        self.assertEqual(list(A_CLUES), f.ch5['evidence'][0])
        self.assertEqual(1, sum(chapter5.CLUE_LOG['a_nest'] in line for line in map(str, f.log[0])))

    def test_solo_rival_brings_the_b_summary_once(self):
        f = field()
        collect(f, 0, A_CLUES[:2])
        self.assertFalse(f.ch5['summary'])
        self.do(f, A_CLUES[2], 'take')
        self.assertTrue(f.ch5['summary'] and f.ch5_b_done(0) and f.ch5_lines_done())
        log = json.dumps(f.log[0], ensure_ascii=False)
        self.assertEqual(1, log.count('皱巴巴的本子'))
        f.tick(.1)
        f.ch5_solo_summary()
        self.assertEqual(1, json.dumps(f.log[0], ensure_ascii=False).count('皱巴巴的本子'))
        # 先自己查完 B 线的话，劲敌就不用再带摘要。
        g = field()
        collect(g, 0, B_CLUES + A_CLUES)
        self.assertFalse(g.ch5['summary'])

    def test_any_order_and_goals(self):
        f = field()
        self.assertEqual(GOALS, f.ch5_goals(0))
        self.assertEqual('a_nest', f.ch5_goal_spot(0, 'xm_camp'))
        collect(f, 0, B_CLUES)
        self.assertEqual('a_nest', f.ch5_goal_spot(0, 'xm_camp'))
        collect(f, 0, ('a_tag', 'a_ring', 'a_nest'))
        self.assertEqual('xm_camp', f.ch5_goal_spot(0, 'xm_camp'))
        self.assertEqual(['xm_camp', 'rival3', GYM, BOSS], f.ch5_goals(0))
        f.players[0].update(region=GORGE, pos=center(30, 28))
        self.assertEqual('xm_camp', f.goal(0)['id'])


class Incident(Helpers, unittest.TestCase):
    def test_only_after_both_lines_and_only_once(self):
        f = field(solo=False)
        self.assertEqual([], self.look(f, 'xm_camp')['buttons'])
        collect(f, 0, A_CLUES)
        self.assertEqual([], self.look(f, 'xm_camp')['buttons'])
        f.ch5_resolve(0, 'xm_camp', 'tell')
        self.assertIsNone(f.ch5['incident'])
        collect(f, 1, B_CLUES)
        self.do(f, 'xm_camp', 'tell', 0)
        self.assertEqual(dict(egg='taken', files=1), f.ch5['incident'])
        self.assertEqual(dict(state='taken', holder=None), f.ch1['eggs']['xiaoman'])
        self.assertEqual('taken', f.view(0)['trip']['eggs']['xiaoman'])
        self.assertIn('好友带走了研究所的资料', json.dumps(f.log[0], ensure_ascii=False))
        self.assertIn('你带走了研究所的资料', json.dumps(f.log[1], ensure_ascii=False))
        # 好友（1 号）再按、重放：不会再出一次事，证据和蛋都不变。
        self.assertEqual([], self.look(f, 'xm_camp', 1)['buttons'])
        logs = [len(f.log[i]) for i in (0, 1)]
        f.ch5_resolve(1, 'xm_camp', 'tell')
        f.act(1, 'resolve', [f.panel[1][1], 'tell'])
        self.assertEqual(logs, [len(f.log[i]) for i in (0, 1)])
        self.assertEqual(dict(state='taken', holder=None), f.ch1['eggs']['xiaoman'])
        # 救助站的蛋（另一颗）不受影响。
        self.assertEqual(fresh_state_ch1_shelter(), f.ch1['eggs']['shelter']['state'])

    def test_solo_the_rival_takes_the_files(self):
        f = field()
        collect(f, 0, A_CLUES)
        self.do(f, 'xm_camp', 'tell')
        self.assertEqual(dict(egg='taken', files=1), f.ch5['incident'])
        self.assertIn('劲敌带走了研究所的资料', json.dumps(f.log[0], ensure_ascii=False))
        self.assertEqual(chapter5.AFTER_CAMP, self.look(f, 'xm_camp')['text'])


def fresh_state_ch1_shelter():
    import chapter1
    return chapter1.fresh_state()['eggs']['shelter']['state']


class Rival(Helpers, unittest.TestCase):
    def duel(self, f, outcome, host=0):
        self.do(f, 'rival3', 'duel', host)
        if not f.solo:
            v = f.invite
            self.assertTrue(v['rival3'])
            f.act(1 - host, 'reply', [v['ticket'], True])
        trial = f.fights[host]
        self.assertTrue(trial.duel and trial.rival3)
        f.finish(host, outcome)
        for i in trial.seats:
            f.close_result(i)
        return trial

    def test_win_lose_draw_all_advance(self):
        for outcome, result in (('A', 'victory'), ('B', 'loss'), ('draw', 'draw')):
            f = field()
            self.duel(f, outcome)
            r = f.ch5['rival']
            self.assertEqual(('done', result), (r['state'], r['result'][0]))
            self.assertTrue(f.ch5_goal_done(0, 'rival3'))
            self.assertEqual([], self.look(f, 'rival3')['buttons'])
            self.assertIn(chapter5.RIVAL_RESULT[result], json.dumps(f.log, ensure_ascii=False))

    def test_solo_rival_uses_the_canyon_team(self):
        f = field()
        self.do(f, 'rival3', 'duel')
        t = f.fights[0]
        foes = t.game.spec['parties'][1]
        self.assertEqual(['stormwolf', 'voltfinch', 'electabuzz'], [u['family'] for u in foes])
        self.assertEqual([lv for _, lv in chapter5.RIVAL_TEAM], [u['level'] for u in foes])
        self.assertTrue(all(20 <= lv <= 23 for _, lv in chapter5.RIVAL_TEAM))
        self.assertEqual('stormwolf', t.foe['form'])
        self.assertEqual([0, 1, 2], t.slots[1])
        # 对战真的跑几帧也不会因为劲敌原来只有一只而越界。
        f.finish(0, 'A')
        self.assertEqual('done', f.ch5['rival']['state'])

    def test_duo_results_follow_the_host(self):
        f = field(solo=False)
        self.duel(f, 'B', host=1)
        self.assertEqual(['victory', 'loss'], f.ch5['rival']['result'])

    def test_retreat_decline_expire_and_ordinary_duels_do_not_count(self):
        f = field(solo=False)
        self.do(f, 'rival3', 'duel', 0)
        f.act(1, 'reply', [f.invite['ticket'], False])
        self.assertIsNone(f.invite)
        f.request(1, 'duel')
        self.assertFalse(f.invite['rival3'])
        f.act(0, 'reply', [f.invite['ticket'], True])
        f.finish(1, 'A')
        for i in (0, 1):
            f.close_result(i)
        self.assertEqual('waiting', f.ch5['rival']['state'])
        self.do(f, 'rival3', 'duel', 0)
        f.now = f.invite['until'] + 1
        f.tick(.1)
        self.assertIsNone(f.invite)
        f.request(0, 'bench_duel')
        f.act(1, 'reply', [f.invite['ticket'], True])
        self.assertFalse(f.fights[0].rival3)
        f.finish(0, 'A')
        for i in (0, 1):
            f.close_result(i)
        self.assertEqual('waiting', f.ch5['rival']['state'])
        self.do(f, 'rival3', 'duel', 0)
        f.act(1, 'reply', [f.invite['ticket'], True])
        f.finish(0, 'retreat')
        self.assertEqual('waiting', f.ch5['rival']['state'])
        # 断线（error）也不算，可以再约。
        for i in (0, 1):
            f.close_result(i)
        self.do(f, 'rival3', 'duel', 0)
        f.act(1, 'reply', [f.invite['ticket'], True])
        f.finish(0, 'error')
        self.assertEqual('waiting', f.ch5['rival']['state'])

    def test_away_rival_blocks_the_solo_duel(self):
        f = field()
        f.ch3['rival'].update(state='done', away_until=f.now + 100)
        self.assertEqual(chapter5.RIVAL_AWAY, self.look(f, 'rival3')['text'])
        f.ch5_resolve(0, 'rival3', 'duel')
        self.assertIsNone(f.fights[0])


class Boss(Helpers, unittest.TestCase):
    def test_cutting_the_power_lets_it_escape(self):
        f = field(solo=False)
        self.assertIn('fight', [c for c, _ in self.look(f, BOSS)['buttons']])
        self.do(f, 'fusebox', 'cut', 1)
        self.assertEqual('cut', f.ch5['boss'])
        self.assertFalse(f.visible_spot(journey.SPOTS[BOSS]))
        self.assertNotIn(BOSS, self.ids(f, Z('room.lab_archive')))
        self.assertIn('电纹鼠', chapter5.CUT_NOTE)
        self.assertTrue(f.ch5_goal_done(0, BOSS) and f.ch5_goal_done(1, BOSS))
        logs = [len(f.log[i]) for i in (0, 1)]
        f.ch5_resolve(0, 'fusebox', 'cut')
        self.assertEqual(logs, [len(f.log[i]) for i in (0, 1)])
        self.assertEqual(chapter5.FUSEBOX_CUT, self.look(f, 'fusebox')['text'])

    def test_a_win_ends_it_and_the_fuse_stays(self):
        f = field()
        self.do(f, BOSS, 'fight')
        f.finish(0, 'A')
        f.close_result(0)
        self.assertEqual('won', f.ch5['boss'])
        self.assertEqual(chapter5.FUSEBOX_WON, self.look(f, 'fusebox')['text'])
        self.assertIn('befriend', [c for c, _ in self.look(f, BOSS)['buttons']])

    def test_no_cut_while_someone_fights_it(self):
        f = field(solo=False)
        # 约编号 07 的邀请还没回复时也不能拉闸（否则对方接受后会打一只已经逃走的伙伴）。
        self.do(f, BOSS, 'coop', 0)
        self.assertEqual(BOSS, f.invite['id'])
        self.assertEqual(chapter5.FUSEBOX_BUSY, self.look(f, 'fusebox', 1)['text'])
        f.ch5_resolve(1, 'fusebox', 'cut')
        self.assertIsNone(f.ch5['boss'])
        f.act(1, 'reply', [f.invite['ticket'], False])
        f.panel[1] = None
        self.do(f, BOSS, 'fight', 0)
        self.assertEqual(chapter5.FUSEBOX_BUSY, self.look(f, 'fusebox', 1)['text'])
        f.ch5_resolve(1, 'fusebox', 'cut')
        self.assertIsNone(f.ch5['boss'])
        f.finish(0, 'B')
        self.assertIsNone(f.ch5['boss'])


class Legend(unittest.TestCase):
    def storm(self, f):
        for t in range(0, 20000, 10):
            if f.sky_at(t) == '雷雨':
                return t
        self.fail('no storm')

    def test_needs_line_a_and_a_storm_and_stays(self):
        f = field()
        t = self.storm(f)
        f.now, f.sky = t, '雷雨'
        self.assertFalse(f.ch5_legend_ready())
        collect(f, 0, A_CLUES)
        self.assertTrue(f.ch5_legend_ready())
        self.assertTrue(f.visible_spot(journey.SPOTS[LEGEND]))
        # 至少留 LEGEND_STAY 秒，并且留到雷雨停了以后 LEGEND_MARGIN 秒。
        end = t
        while f.sky_at(end) == '雷雨':
            end += 10
        self.assertGreaterEqual(f.ch5_legend_until, max(t + chapter5.LEGEND_STAY, end + chapter5.LEGEND_MARGIN - 20))
        f.now, f.sky = end + 60, f.sky_at(end + 60)
        self.assertNotEqual('雷雨', f.sky)
        self.assertTrue(f.ch5_legend_ready())
        f.now = f.ch5_legend_until + 1
        f.sky = '晴'
        self.assertFalse(f.ch5_legend_ready())
        # 没下雷雨就不出现。
        g = field()
        collect(g, 0, A_CLUES)
        g.now, g.sky = t, '晴'
        self.assertFalse(g.ch5_legend_ready())

    def test_level_and_per_seat_challenge(self):
        s = journey.SPOTS[LEGEND]
        f = field(solo=False)
        self.assertEqual(24, f.spot_level(0, s))
        collect(f, 0, A_CLUES)
        f.now, f.sky = self.storm(f), '雷雨'
        for i in (0, 1):
            f.players[i].update(region=s['z'], pos=center(s['x'], s['y']))
            f.panel[i] = None
            f.act(i, 'site', LEGEND)
        buttons = [[c for c, _ in f.view(i)['trip']['point']['buttons']] for i in (0, 1)]
        self.assertIn('fight', buttons[0])
        self.assertEqual([], buttons[1])
        self.assertEqual(chapter5.LEGEND_WAIT, f.view(1)['trip']['point']['text'])


class Saves(Helpers, unittest.TestCase):
    def room(self, folder):
        r = Room()
        r.path = Path(folder) / 'CH5STORY.gz'
        r.tokens = ['Alice', 'Bob']
        g = r.game
        g.explore = True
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
            collect(f, 0, A_CLUES)
            collect(f, 1, B_CLUES[:2] + B_CLUES[2:])
            f.ch5['rival'].update(state='done', result=['loss', 'victory'])
            f.ch5['boss'] = 'cut'
            f.ch5_incident(0)
            saves.checkpoint(r)
            raw = json.loads(gzip.decompress(r.path.read_bytes()))
            self.assertEqual(2, raw['version'])
            back = self.restored(r)
            self.assertEqual(f.ch5, back.ch5)
            self.assertEqual(dict(state='taken', holder=None), back.ch1['eggs']['xiaoman'])
            # 存两次、读两次，蛋和证据都不会多出来。
            saves.checkpoint(r)
            again = self.restored(r)
            self.assertEqual(f.ch5, again.ch5)
            self.assertEqual(1, sum(1 for k in ('shelter', 'xiaoman') if again.ch1['eggs'][k]['state'] == 'taken'))
            # 坏数据逐项丢回默认值。
            raw['chapter5'] = {'evidence': [['a_nest', 'a_nest', 'evil', 5, 'b_log'], 'x', ['a_tag']],
                               'summary': 'yes', 'rival': {'state': 'done', 'result': ['victory', 7]},
                               'boss': 'exploded', 'incident': {'egg': 'taken', 'files': 9}}
            self.write(r, raw)
            back = self.restored(r)
            self.assertEqual([['a_nest', 'b_log'], []], back.ch5['evidence'])
            self.assertEqual(dict(state='done', result=['victory', None]), back.ch5['rival'])
            self.assertEqual((False, None, None), (back.ch5['summary'], back.ch5['boss'], back.ch5['incident']))
            # 基地事件对不上（两条线没查完、或 files 不对）：丢掉，蛋回到小满手里。
            self.assertEqual(dict(state='carried', holder='小满'), back.ch1['eggs']['xiaoman'])
            # 第一章说蛋被带走了、第五章却没出过事：以第五章为准，蛋还在小满那儿。
            raw['chapter5'] = fresh_state()
            raw['chapter1']['eggs']['xiaoman'] = {'state': 'taken', 'holder': None}
            self.write(r, raw)
            self.assertEqual(dict(state='carried', holder='小满'), self.restored(r).ch1['eggs']['xiaoman'])
            # 反过来：第五章出过事、第一章还写着 carried（比如只回滚了那一段）：蛋按第五章算被带走。
            raw['chapter5'] = f.ch5_state()
            raw['chapter1']['eggs']['xiaoman'] = {'state': 'carried', 'holder': '小满'}
            self.write(r, raw)
            self.assertEqual(dict(state='taken', holder=None), self.restored(r).ch1['eggs']['xiaoman'])
            # 旧存档（第五章之前写的）没有 chapter5：读成初始状态；垃圾数据也一样。
            for bad in (None, 'garbage', 7, [1, 2], {'evidence': None, 'rival': 'x', 'incident': []}):
                if bad is None:
                    raw.pop('chapter5', None)
                else:
                    raw['chapter5'] = bad
                raw['chapter1']['eggs']['xiaoman'] = {'state': 'carried', 'holder': '小满'}
                self.write(r, raw)
                self.assertEqual(fresh_state(), self.restored(r).ch5, bad)

    def test_solo_summary_needs_line_a(self):
        with tempfile.TemporaryDirectory() as folder:
            r = self.room(folder)
            f = r.game.field
            f.solo = True
            saves.checkpoint(r)
            raw = json.loads(gzip.decompress(r.path.read_bytes()))
            raw['chapter5'] = {'summary': True, 'evidence': [[], ['b_log']]}
            self.write(r, raw)
            back = self.restored(r)
            self.assertFalse(back.ch5['summary'])
            self.assertIsNone(back.ch5['incident'])


class NothingEscapes(Helpers, unittest.TestCase):
    def test_tick_act_view_survive_bad_state(self):
        f = field(solo=False)
        collect(f, 0, A_CLUES)
        calls = []
        real = f._ch5_resolve

        def spy(i, key, cmd):
            calls.append((key, cmd))
            return real(i, key, cmd)
        with patch.object(f, '_ch5_resolve', side_effect=spy):
            for k in sorted(STORY):
                a = self.look(f, k, 1)
                for cmd, _ in a['buttons']:
                    f.panel[1] = None
                    self.look(f, k, 1)
                    f.act(1, 'resolve', [f.panel[1][1], cmd])
                    f.invite = None
            acted = {k for k, _ in calls}
            for k in sorted(STORY):
                for cmd in ('take', 'tell', 'cut', 'duel', 'bogus', None, 3, [1], {'x': 1}):
                    f.ch5_resolve(0, k, cmd)
                    f.ch5_resolve(1, k, cmd)
        # 面板按钮那一轮就真的进了 _ch5_resolve。
        self.assertTrue({*B_CLUES, 'fusebox', 'rival3'} <= acted, acted)
        self.assertTrue(any(cmd in (None, 3, 'bogus') for _, cmd in calls))
        for k in (GYM, BOSS, LEGEND, 'elite_gorge'):
            f.act(0, 'site', k)
        for broken in (None, 5, {'evidence': 'x'}, {'rival': None}, {'evidence': [[], []], 'summary': 1, 'boss': 'odd',
                       'rival': dict(state='odd', result=[]), 'incident': 'egg'}):
            f.ch5 = broken
            f.tick(.1)
            f.view(0)
            f.view(1)
            self.assertEqual(fresh_state(), f.ch5)
        # 剧情面板、结算、对战结果的入口里抛错也不外泄。
        f.ch5 = fresh_state()
        with patch.object(f, 'ch5_line', side_effect=RuntimeError('boom')):
            self.assertEqual('', f.ch5_panel(0, 'xm_camp', 1)['text'])
            f.ch5_after_trial(Trial(f, 0, journey.SPOTS[BOSS], False), 'A')
            f.ch5_view(0)
            f.ch5_legend_ready()
        with patch.object(f, 'record', side_effect=RuntimeError('boom')):
            f.ch5_resolve(0, 'a_nest', 'take')
            f.tick(.1)


class Text(unittest.TestCase):
    """验收：第五章的文案、客户端字符串和数据里都没有白川、十年，也不写实验的失控经过。"""

    def texts(self):
        out = []
        for name in dir(chapter5):
            v = getattr(chapter5, name)
            if isinstance(v, (str, dict, tuple)) and name.isupper():
                out.append(json.dumps(v, ensure_ascii=False))
        for k in CH5_KEYS:
            out.append(json.dumps(journey.SPOTS[k], ensure_ascii=False))
            for table in (journey.CLUES, journey.AFTER, journey.DETAIL, journey.TRAIL_TEXT, journey.LEGENDS):
                if k in table:
                    out.append(json.dumps(table[k], ensure_ascii=False))
        for z in NEW:
            out.append(json.dumps({k: v for k, v in ZONES[z].items() if isinstance(v, (str, list, tuple, dict))},
                                  ensure_ascii=False))
        for row in ROOM_TABLE:
            if row[0] in ROOM_IDS:
                out.append(json.dumps(row, ensure_ascii=False))
                out.append(json.dumps(FURNITURE[ROOM_TABLE.index(row)], ensure_ascii=False))
        for g in (g for z in NEW for g in GATES[z]):
            out.append(g['name'])
        out.append((ROOT / 'data/i18n/chapter5.json').read_text())
        out.append((ROOT / 'data/chapter5/creatures.json').read_text())
        # 客户端：网页里的全部脚本（第五章的门面、配乐、画法都在这里）。
        for path in sorted((Path(__file__).parent / 'web').glob('*.js')):
            out.append(path.read_text())
        return out

    def test_no_forbidden_words(self):
        texts = self.texts()
        self.assertGreater(len(texts), 40)
        joined = '\n'.join(texts)
        self.assertIn('小满', joined)
        self.assertIn('实验', joined)
        for word in FORBIDDEN:
            self.assertNotIn(word, joined)

    def test_goals_cover_the_chapter(self):
        self.assertTrue(set(GOALS) <= set(journey.SPOTS))
        self.assertTrue(set(CLUES) <= set(GOALS))
        self.assertTrue(STORY <= set(journey.SPOTS))


if __name__ == '__main__':
    unittest.main()
