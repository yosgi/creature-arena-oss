"""第五章的世界：三片区域挂在铁道旁荒地东边（钟楼区接入后多一条雷雨栈桥）、峡谷道馆、A / B 两条线按人隔离、
第三次劲敌战（rival3 标记）、编号 07（打赢或拉闸）、基地出事和小满的蛋、鸣霆的雷雨窗口、存档往返和坏数据、
所有入口不抛异常、文案不碰白川和十年、不写实验的失控经过。"""
import gzip
import json
import math
import shutil
import subprocess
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
from field_data import CHAPTER5_ORIGINAL
from wild import WORLD

ROOT = Path(__file__).resolve().parents[2]
ZONE_IDS = ('thunder_gorge', 'cliff_wind', 'lab_yard')
GORGE, CLIFF, LAB = (Z(z) for z in ZONE_IDS)
NEW = (GORGE, CLIFF, LAB)
ROOM_IDS = ('room.gorge_gym', 'room.lab_main', 'room.lab_archive')
CH5_KEYS = {k for k, s in journey.SPOTS.items()
            if (s['z'] if s['z'] < OUTDOORS else ROOMS[s['z'] - OUTDOORS][0]) in NEW}
# 第五章可以说「实验」「失踪」；不能出现白川、十年，也不写实验怎么出的事。
FORBIDDEN = ('白川', '十年', '失控', '事故', '爆炸', '暴走', '出了事', '出事故', '实验失败', '实验出错',
             '变异', '改造', '注射', '惨剧')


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
        """第四章合并以后：断崖风道南口 (32,41) 的雷雨栈桥接钟楼区北口 (32,5)，钟楼区在风道正南。"""
        clock = Z('clock_district')
        south = [g for g in GATES[CLIFF] if g['to'] == clock]
        self.assertEqual(['雷雨栈桥'], [g['name'] for g in south])
        self.assertEqual((32, 41), (south[0]['x'], south[0]['y']))
        north = [g for g in GATES[clock] if g['to'] == CLIFF]
        self.assertEqual(['雷雨栈桥'], [g['name'] for g in north])
        self.assertEqual((32, 5), (north[0]['x'], north[0]['y']))
        self.assertEqual(zone_grid(CLIFF)[0], zone_grid(clock)[0])
        self.assertEqual(zone_grid(CLIFF)[1] + 1, zone_grid(clock)[1])
        self.assertFalse([g for g in GATES[GORGE] if g['to'] == clock])
        first = GATES[CLIFF][0]
        self.assertTrue(route(center(first['x'], first['y']), center(32, 41), CLIFF, travel=True, blocked=worst(CLIFF)))

    def test_storm_pier_waits_for_chapter_four(self):
        if 'clock_district' in REGION_INDEX:
            self.skipTest('钟楼区已经合进来，上一条测试接手')
        self.assertNotIn('雷雨栈桥', [g['name'] for z in range(OUTDOORS) for g in GATES[z]])

    def test_cliff_south_edge_is_kept_free(self):
        """断崖风道南边正中三分之一（栈桥接在这里）不放建筑、门和水面；也没有别的出入口占着。"""
        rows = MAPS[CLIFF]['rows']
        for y in range(38, 48):
            for x in range(21, 43):
                self.assertNotIn(rows[y][x], '~+', (x, y))
        self.assertFalse([r for r in ROOMS if r[0] == CLIFF])
        self.assertFalse(ZONES[CLIFF].get('landmarks'))
        for g in GATES[CLIFF]:
            if g['to'] != REGION_INDEX.get('clock_district'):
                self.assertFalse(g['y'] >= 38 and 21 <= g['x'] <= 42, g['name'])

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

    def test_story_music_variants(self):
        """评审 F9：基地出事以后研究所一带换成极简工业风（cave 的 bare），峡谷下雷雨时加雷雨鼓
        （mountain 的 thunderstorm）。客户端读 trip.chapter5 和天气，在 audio.chapterMusic 里换变体。"""
        web = Path(__file__).parent / 'web'
        audio, game = (web / 'audio.js').read_text(), (web / 'game.js').read_text()
        for v in ('thunderstorm:', 'bare:', "case 'storm':"):
            self.assertIn(v, audio)
        self.assertIn('export function chapterMusic', audio)
        self.assertIn('chapterMusic(zoneMusic[region], regionIds[region], s.trip?.chapter5, sky)', game)
        self.assertIn('incident', json.dumps(field().ch5_view(0)['chapter5']))
        node = shutil.which('node')
        if not node:
            return
        script = ("import(process.argv[1]).then(m => console.log(JSON.stringify(['lab_yard', 'room.lab_main', "
                  "'room.lab_archive', 'thunder_gorge', 'room.gorge_gym'].map(id => [m.chapterMusic(undefined, id, "
                  "{incident: true}, '晴'), m.chapterMusic(undefined, id, {incident: false}, '雷雨')]))))")
        out = json.loads(subprocess.run([node, '-e', script, (web / 'audio.js').as_uri()], capture_output=True,
                                        text=True, check=True).stdout)
        bare, storm = dict(family='cave', variant='bare'), dict(family='mountain', variant='thunderstorm')
        self.assertEqual([[bare, None], [bare, None], [bare, None], [None, storm], [None, None]], out)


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

    def test_obstacle_ids_leave_room_for_chapter_four(self):
        """障碍 id 按章节分段：第四章 37–39，第五章 40–42（存档按 id 记，不能复用）。
        第四章合并前 37–39 是空号；合并后 id 正好连续。"""
        from skills import BY_ID, OBSTACLES
        mine = sorted(o['id'] for z in NEW for o in BY_ZONE[z])
        self.assertEqual([40, 41, 42], mine)
        ids = [o['id'] for o in OBSTACLES]
        if 'clock_district' in REGION_INDEX:
            self.assertEqual(list(range(43)), ids)
        else:
            self.assertEqual(list(range(37)) + [40, 41, 42], ids)
        self.assertEqual(set(ids), set(BY_ID))


class Gym(Helpers, unittest.TestCase):
    def test_badge_seven_and_levels(self):
        """峡谷道馆按第 7 枚徽章设计：带着前面所有道馆的徽章来，赢了正好 7 枚（第四章的雾港道馆合并以后）。
        第四章还没合进来时前面只有 5 座，赢了是 6 枚；等级上限表里第 7 枚对应的上限仍要够得着首发等级。"""
        from growth import level_cap
        s = journey.SPOTS[GYM]
        self.assertEqual(('峡谷徽章', 22, 'electric'), (s['badge'], s['level'], s['terrain']))
        self.assertIn(s['bench_level'], (20, 21))
        self.assertGreaterEqual(level_cap(7), s['level'])
        self.assertLess(level_cap(5), s['level'])
        others = sorted(k for k, v in journey.SPOTS.items() if v.get('badge') and k != GYM)
        f = field()
        win(f, 0, *others)
        self.do(f, GYM, 'fight')
        self.assertIsInstance(f.fights[0], Trial)
        self.assertEqual('electric', f.fights[0].game.spec['terrain'])
        f.finish(0, 'A')
        f.close_result(0)
        self.assertEqual(len(others) + 1, f.badge_count(0))
        if 'clock_district' in REGION_INDEX:
            self.assertEqual(7, f.badge_count(0))
        else:
            self.assertEqual(6, f.badge_count(0))
        self.assertIn('峡谷徽章', f.view(0)['trip']['badges'])
        # 再赢一次不重复发徽章、首胜金币。
        coins, badges = f.life.coins[0], f.badge_count(0)
        self.do(f, GYM, 'fight')
        f.finish(0, 'A')
        self.assertEqual(badges, f.badge_count(0))
        self.assertEqual(coins + 4, f.life.coins[0])

    def test_early_arrival_is_hard_but_works(self):
        """零徽章也能挑战（等级上限 10 对 Lv22），不报错。第五章所有对手的等级都在 1.48 封顶以下：
        这里按未封顶的公式算，等级调高到封顶以上时这条会失败（不靠 stat_multiplier 自己的封顶）。"""
        from growth import GROWTH, stat_multiplier
        f = field()
        self.assertEqual(10, f.level_cap(0))
        self.do(f, GYM, 'fight')
        t = f.fights[0]
        foes = t.game.spec['parties'][1]
        self.assertEqual(journey.SPOTS[GYM]['level'], foes[0]['level'])
        self.assertGreater(foes[0]['level'], f.level_cap(0) + 10)
        for team in t.game.spec['parties']:
            for u in team:
                self.assertAlmostEqual(stat_multiplier(u['level']), u['mult'])

        def raw(lv):
            until = GROWTH['until']
            return GROWTH['step']*(min(lv, until)-1) + GROWTH['late_step']*max(0, lv-until)
        levels = [journey.SPOTS[k]['level'] for k in CH5_KEYS if journey.SPOTS[k].get('level')]
        levels += [journey.SPOTS[k].get('bench_level', 0) for k in CH5_KEYS] + [lv for _, lv in chapter5.RIVAL_TEAM]
        self.assertIn(24, levels)
        for lv in levels:
            self.assertLess(raw(lv), GROWTH['max_bonus'], lv)
        f.finish(0, 'B')
        self.assertEqual(0, f.badge_count(0))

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


class Aftermath(Helpers, unittest.TestCase):
    """评审 F5、F7、F8：出事以后第一章帐篷的对白、单人摘要的时机、双人营地进度、关键时刻立即存档。"""

    def test_tent_no_longer_shows_the_egg_after_it_is_taken(self):
        import chapter1
        f = field()
        f.ch1['lost'].update(pup='home', met=True)
        before = self.look(f, 'xiaoman_tent')['text']
        self.assertIn(before, chapter1.TENT_CHAT)
        collect(f, 0, A_CLUES)
        f.ch5_incident(0)
        for now in range(0, 600, 60):
            f.now = now
            text = self.look(f, 'xiaoman_tent')['text']
            self.assertIn(text, chapter1.TENT_TAKEN)
            self.assertNotIn('蛋还在包里', text)
            self.assertNotIn('这是我自己的蛋', text)
        f.ch1['eggs']['shelter']['state'] = 'hatched'
        self.assertEqual(chapter1.TENT_HATCHED_TAKEN, self.look(f, 'xiaoman_tent')['text'])
        # 还没送回小枫时（开放世界里可能先出事）：等待和初遇的对白也不提包里的蛋。
        f.ch1['lost'].update(pup='lost', met=True)
        self.assertEqual(chapter1.TENT_WAIT_TAKEN, self.look(f, 'xiaoman_tent')['text'])
        f.ch1['lost'].update(met=False)
        self.assertEqual(chapter1.XIAOMAN_FIND_TAKEN, self.look(f, 'xiaoman')['text'])
        for text in (chapter1.TENT_WAIT_TAKEN, chapter1.XIAOMAN_FIND_TAKEN, chapter1.XIAOMAN_REUNION_TAKEN,
                     chapter1.TENT_HATCHED_TAKEN, *chapter1.TENT_TAKEN):
            self.assertNotIn('蛋还在', text)
            self.assertNotIn('包里是', text)

    def test_solo_summary_fits_the_moment(self):
        f = field()
        collect(f, 0, A_CLUES)
        self.assertIn(chapter5.SOLO_SUMMARY, f.log[0])
        self.assertLess(f.log[0].index(chapter5.A_DONE), f.log[0].index(chapter5.SOLO_SUMMARY))
        # 摘要在 A 线查完那一刻出现：不能再说「等你查完失踪的事」，而是指向营地；路牌这时也指向营地。
        self.assertNotIn('等你查完', chapter5.SOLO_SUMMARY)
        self.assertIn('营地', chapter5.SOLO_SUMMARY)
        self.assertEqual('xm_camp', f.ch5_goal_spot(0, 'xm_camp'))

    def test_duo_camp_shows_each_seat(self):
        f = field(solo=False)
        collect(f, 0, A_CLUES)
        collect(f, 1, B_CLUES)
        text = self.look(f, 'xm_camp', 0)['text']
        self.assertIn('A 线（查失踪）：你 3 / 3，好友 0 / 3', text)
        self.assertIn('B 线（查实验）：你 0 / 3，好友 3 / 3', text)
        self.assertIn(chapter5.CAMP_READY.strip(), text)
        other = self.look(f, 'xm_camp', 1)['text']
        self.assertIn('B 线（查实验）：你 3 / 3，好友 0 / 3', other)

    def test_key_moments_ask_for_an_immediate_save(self):
        f = field(solo=False)
        f.want_save = False
        self.do(f, 'a_nest', 'take', 0)
        self.assertTrue(f.want_save)
        f.want_save = False
        self.do(f, 'fusebox', 'cut', 0)
        self.assertTrue(f.want_save)
        g = field()
        g.want_save = False
        self.do(g, BOSS, 'fight')
        g.finish(0, 'A')
        self.assertEqual('won', g.ch5['boss'])
        self.assertTrue(g.want_save)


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
            log = json.dumps(f.log, ensure_ascii=False)
            self.assertIn(f.ch5_word(chapter5.RIVAL_RESULT[result]), log)
            # 评审 F6：单人时 AI 劲敌不叫「好友」（结果、桥栏上的雷纹石、面板都一样）。
            panel = self.look(f, 'rival3')['text']
            for text in (log, panel):
                self.assertNotIn('好友', text)
            self.assertIn('劲敌', panel)
            self.assertTrue(f.want_save)

    def test_duo_wording_and_tone_after_the_incident(self):
        """双人仍叫「好友」；基地出事以后，铁索桥的约战换成不轻松的那一版（评审 F7）。"""
        f = field(solo=False)
        self.assertEqual(chapter5.RIVAL_READY, self.look(f, 'rival3')['text'])
        collect(f, 0, A_CLUES)
        collect(f, 1, B_CLUES)
        f.ch5_incident(0)
        self.assertEqual(chapter5.RIVAL_READY_AFTER, self.look(f, 'rival3')['text'])
        g = field()
        collect(g, 0, A_CLUES)
        g.ch5_incident(0)
        text = self.look(g, 'rival3')['text']
        self.assertEqual(g.ch5_word(chapter5.RIVAL_READY_AFTER), text)
        self.assertNotIn('好友', text)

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

    def bounds(self, f):
        """第一场雷雨的开始和结束时刻（按 sky_at 每 10 秒数）。"""
        t = self.storm(f)
        end = t
        while f.sky_at(end) == '雷雨':
            end += 10
        return t, end

    def test_needs_line_a_and_a_storm_and_stays(self):
        f = field()
        t, end = self.bounds(f)
        f.now, f.sky = t, '雷雨'
        self.assertFalse(f.ch5_legend_ready())
        collect(f, 0, A_CLUES)
        self.assertTrue(f.ch5_legend_ready())
        self.assertTrue(f.visible_spot(journey.SPOTS[LEGEND]))
        # 至少留 LEGEND_STAY 秒，并且留到雷雨停了以后 LEGEND_MARGIN 秒。
        want = max(t + chapter5.LEGEND_STAY, end + chapter5.LEGEND_MARGIN)
        self.assertEqual(want, f.ch5_legend_end())
        f.now, f.sky = end + 60, f.sky_at(end + 60)
        self.assertNotEqual('雷雨', f.sky)
        self.assertTrue(f.ch5_legend_ready())
        f.now = want - 1
        self.assertTrue(f.ch5_legend_ready())
        f.now = want
        f.sky = f.sky_at(want)
        self.assertFalse(f.ch5_legend_ready())
        # 雷雨来之前也不在。
        f.now = t - 10
        self.assertFalse(f.ch5_legend_ready())
        # 没下雷雨就不出现。
        g = field()
        collect(g, 0, A_CLUES)
        g.now, g.sky = t - 100, '晴'
        self.assertFalse(g.ch5_legend_ready())

    def test_arriving_after_the_storm_with_nobody_watching(self):
        """评审 F3：雷雨时谁都不在峡谷（没人调用过 ch5_legend_ready），雨停 100 秒后才赶到，鸣霆照样在。"""
        f = field(solo=False)
        t, end = self.bounds(f)
        collect(f, 0, A_CLUES)
        for now in range(0, end + 100, 30):
            f.now = now
            f.tick(.1)
        f.now = end + 100
        f.sky = f.sky_at(f.now)
        self.assertNotEqual('雷雨', f.sky)
        self.assertTrue(f.ch5_legend_ready())
        # 下一轮天气循环里同样按天气算。
        from journey import SKY_SPAN
        f.now = t + sum(SKY_SPAN) + 10
        self.assertTrue(f.ch5_legend_ready())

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


class LegendJoin(Helpers, unittest.TestCase):
    """评审 F4：同伴自己没查完 A 线时，不能通过邀请 / 接受邀请 / 离线代打一起挑战鸣霆，也拿不到胜利和奖励。"""

    def ready(self):
        f = field(solo=False)
        collect(f, 0, A_CLUES)
        f.now = next(t for t in range(0, 20000, 10) if f.sky_at(t) == '雷雨')
        f.sky = '雷雨'
        return f

    def test_cannot_invite_a_partner_without_line_a(self):
        f = self.ready()
        self.do(f, LEGEND, 'coop', 0)
        self.assertIsNone(f.invite)
        self.assertIsNone(f.fights[0])
        self.assertIn(chapter5.PARTNER_WAIT, json.dumps(f.view(0)['notice'], ensure_ascii=False))

    def test_accepting_a_stale_invite_is_refused(self):
        f = self.ready()
        self.look(f, LEGEND, 0)
        # 一张绕过 request 检查的旧邀请（比如邀请发出后同伴的状态变了）：接受时再查一次。
        f.ticket += 1
        f.invite = dict(host=0, id=LEGEND, ticket=f.ticket, until=f.now + 35, rival2=False, rival3=False, name='共同挑战')
        coins = f.life.coins[1]
        f.act(1, 'reply', [f.ticket, True])
        self.assertEqual([None, None], f.fights)
        self.assertIsNone(f.invite)
        self.assertNotIn(LEGEND, f.seen[1])
        self.assertEqual(coins, f.life.coins[1])

    def test_offline_partner_does_not_ride_along(self):
        f = self.ready()
        f.offline[1] = True
        self.look(f, LEGEND, 0)
        coins = f.life.coins[1]
        f.request(0, LEGEND, True)
        t = f.fights[0]
        self.assertIsInstance(t, Trial)
        self.assertEqual([0], t.seats)
        self.assertIsNone(f.fights[1])
        f.finish(0, 'A')
        self.assertEqual('胜利', f.seen[0][LEGEND])
        self.assertNotIn(LEGEND, f.seen[1])
        self.assertEqual(coins, f.life.coins[1])
        # 之后 1 号查完 A 线：没打过就不会直接出「结交」。
        f.offline[1] = False
        f.close_result(0)
        collect(f, 1, A_CLUES)
        self.assertNotIn('befriend', [c for c, _ in self.look(f, LEGEND, 1)['buttons']])

    def test_a_partner_with_line_a_can_join(self):
        f = self.ready()
        collect(f, 1, A_CLUES)
        self.do(f, LEGEND, 'coop', 0)
        self.assertEqual(LEGEND, f.invite['id'])
        self.look(f, LEGEND, 0)
        f.act(1, 'reply', [f.invite['ticket'], True])
        self.assertEqual([0, 1], f.fights[0].seats)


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

    def test_restart_in_the_middle_of_the_legend_window(self):
        """评审 F3：鸣霆出现的窗口里存档、重开房间：读回来以后还在，窗口结束时刻不变。"""
        with tempfile.TemporaryDirectory() as folder:
            r = self.room(folder)
            f = r.game.field
            collect(f, 0, A_CLUES)
            t = next(t for t in range(0, 20000, 10) if f.sky_at(t) == '雷雨')
            end = t
            while f.sky_at(end) == '雷雨':
                end += 10
            f.now = end + 30
            f.sky = f.sky_at(f.now)
            self.assertTrue(f.ch5_legend_ready())
            want = f.ch5_legend_end()
            saves.checkpoint(r)
            back = self.restored(r)
            self.assertEqual(f.now, back.now)
            self.assertTrue(back.ch5_legend_ready())
            self.assertEqual(want, back.ch5_legend_end())
            # 读档修复（load_ch5）也不影响窗口。
            back.load_ch5(back.ch5_state())
            self.assertTrue(back.ch5_legend_ready())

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
        # 图鉴身份：第五章原创的 7 族。
        for key in sorted(CHAPTER5_ORIGINAL):
            out.append((ROOT / f'data/identity/{key}.json').read_text())
        # journey.py 里写在代码中间的第五章字符串（提到第五章、rival3 或第五章地点的那些行）。
        marks = ('ch5', 'chapter5', 'rival3', *CH5_KEYS)
        for line in (Path(__file__).parent / 'journey.py').read_text().splitlines():
            if any(m in line for m in marks):
                out.append(line)
        # 第一章里出事以后的对白（帐篷、树林）。
        import chapter1
        out += [json.dumps(getattr(chapter1, n), ensure_ascii=False) for n in dir(chapter1) if n.endswith('_TAKEN')]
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
