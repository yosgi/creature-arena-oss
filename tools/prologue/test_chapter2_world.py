"""第二章的世界：两片新野外与三间屋、通路、野生伙伴、精英与霸主、两场合作战、友谊赛与复赛、
分头取证、最后一封信、末班车与栗子的去留、存档、文案检查。验收条目见 docs/content_expansion_plan.md「M2」。"""
import gzip
import json
import re
import tempfile
import unittest
from unittest import mock
from collections import deque
from pathlib import Path

import chapter2
import story
import journey
import saves
from chapter2 import STORY, fresh_state, HALVES
from field_data import CHAPTER2_EVOLVED, CHAPTER2_ORIGINAL, CHAPTER2_POOLS, CHAPTER2_SPECIES, FORMS, POOLS, GATE_CLEARANCE
from journey import SPOTS, TRAILS
from life import HOUR
from regions import (GATES, MAPS, NAMES, OUTDOORS, ROOMS, ROOM_TABLE, FURNITURE, SITES, ZONES, Z, cell, center,
                     clear, near_gate, route, zone_look)
from rooms import Room
from test_chapter1_world import Helpers, cleared_gym_staff, field, gate, walk, worst
from trials import Trial
from wild import WORLD, calm_spot, PERCH_CAP

LANE, WASTE, TOWNLET = Z('persimmon_lane'), Z('railside_waste'), Z('maple_bridge')
STATION, TOWER, HOME7 = Z('room.maple_station'), Z('room.signal_tower'), Z('room.lane_seven')
NEW = (LANE, WASTE)
ROOT = Path(__file__).resolve().parents[2]
BANNED = ('实验', '联盟', '失踪')


def at(f, hour):
    f.life.offset = hour*HOUR - f.now


class Layout(unittest.TestCase):
    def test_ids_order_and_rooms(self):
        self.assertEqual(['persimmon_lane', 'railside_waste'], [a['id'] for a in ZONES[15:17]])
        self.assertEqual(['柿子巷', '铁道旁荒地'], NAMES[15:17])
        self.assertEqual(['room.maple_station', 'room.signal_tower', 'room.lane_seven'],
                         [r[0] for r in ROOM_TABLE[12:15]])
        self.assertEqual([TOWNLET, WASTE, LANE], [ROOMS[z-OUTDOORS][0] for z in (STATION, TOWER, HOME7)])
        # 车站原来的地标变成了枫桥站的门面：占格不变，地图上只有一座站房。
        self.assertEqual(1, sum(b == (32, 13, 'station') for b in MAPS[TOWNLET]['buildings']))
        for z in NEW:
            self.assertEqual((64, 48), (len(MAPS[z]['rows'][0]), len(MAPS[z]['rows'])))
            self.assertGreaterEqual(sum(g['kind'] == 'gate' for g in GATES[z]), 2)
            self.assertEqual(2, ZONES[z]['chapter'])

    def test_links_from_the_plan(self):
        links = {(NAMES[a], NAMES[g['to']], g['name']) for a in range(OUTDOORS) for g in GATES[a] if g['kind'] == 'gate'}
        for row in [('枫桥镇', '柿子巷', '柿子巷口'), ('柿子巷', '铁道旁荒地', '铁道小路'),
                    ('铁道旁荒地', '赤岩谷', '旧铁路桥'), ('赤岩谷', '铁道旁荒地', '旧铁路桥')]:
            self.assertIn(row, links)
        self.assertEqual([3, -2], zone_look(LANE)['grid'])
        self.assertEqual([3, -1], zone_look(WASTE)['grid'])

    def test_looks_and_music(self):
        self.assertEqual(dict(family='town', variant='dusk'), WORLD['looks'][LANE]['music'])
        self.assertEqual(dict(family='mountain', variant='rails'), WORLD['looks'][WASTE]['music'])
        self.assertEqual(30, WORLD['looks'][WASTE]['rails'])


class Routes(unittest.TestCase):
    """开放世界：从潮汐镇两条方向都能走到第二章，障碍都在也走得通，没有单行道。"""

    def test_reachable_both_ways(self):
        seen, todo = {Z('tide_town')}, deque([Z('tide_town')])
        while todo:
            z = todo.popleft()
            for g in GATES[z]:
                if g['to'] < OUTDOORS and g['to'] not in seen:
                    seen.add(g['to'])
                    todo.append(g['to'])
        self.assertTrue(set(NEW) <= seen)
        for z in NEW:
            ins = {a for a in range(OUTDOORS) for g in GATES[a] if g['to'] == z}
            self.assertGreaterEqual(len(ins), 2, NAMES[z])

    def test_every_gate_and_door_walkable_with_obstacles(self):
        for z in (LANE, WASTE, Z('red_rock_valley'), TOWNLET):
            for g in GATES[z]:
                self.assertTrue(route(center(32, 24), center(g['x'], g['y']), z, True, worst(z)), (NAMES[z], g['name']))

    def test_a_trainer_walks_from_red_rock_to_the_station(self):
        f = field()
        p = f.players[0]
        p.update(region=Z('red_rock_valley'), pos=center(32, 24))
        walk(self, f, 0, Z('red_rock_valley'), gate(Z('red_rock_valley'), WASTE))
        walk(self, f, 0, WASTE, gate(WASTE, LANE))
        walk(self, f, 0, LANE, gate(LANE, TOWNLET))
        walk(self, f, 0, TOWNLET, gate(TOWNLET, STATION))
        self.assertEqual(STATION, p['region'])

    def test_every_chapter_two_spot_reachable(self):
        for k, s in SPOTS.items():
            if s['z'] in NEW + (STATION, TOWER, HOME7) or k in ('tide_rematch', 'wind_rematch'):
                start = center(32, 24) if s['z'] < OUTDOORS else center(5, 7)
                self.assertTrue(route(start, center(s['x'], s['y']), s['z'], True, worst(s['z'])), k)


class Pools(unittest.TestCase):
    def test_pools_and_bands(self):
        self.assertEqual(list(CHAPTER2_POOLS.values()), POOLS[15:17])
        f = field(seed=3)
        for z in NEW:
            ms = [m for m in f.wild.values() if m['region'] == z]
            self.assertTrue(ms)
            for m in ms:
                low, high = CHAPTER2_SPECIES[m['key']][2]
                self.assertTrue(low <= m['level'] <= high, m)

    def test_half_original_half_reused(self):
        original = [k for k, v in CHAPTER2_SPECIES.items() if v[5]]
        self.assertEqual(6, len(original))
        self.assertEqual(12, len(CHAPTER2_SPECIES))
        home = set().union(*POOLS[:15])
        self.assertFalse(home & set(CHAPTER2_SPECIES))

    def test_aggressive_never_in_station_or_lane(self):
        """验收 5：凶猛种不刷在车站内和柿子巷主街。"""
        self.assertFalse(calm_spot(LANE, center(20, 24)))
        self.assertFalse(calm_spot(STATION, center(5, 5)))
        f = field(seed=9)
        for _ in range(300):
            f.spawn(LANE, list(SITES[LANE][0]))
            m = f.spawn(WASTE, list(SITES[WASTE][0]), 'alleyhound')
            x, y = cell(m['pos'])
            self.assertFalse(near_gate(WASTE, x, y, GATE_CLEARANCE))
        # 点名要凶猛种也一样：柿子巷是小镇，没有能出生的地方，换成本区最温和的那只（评审 C5）。
        for key in ('alleyhound', 'tinbeetle', 'lanewarden'):
            self.assertEqual(POOLS[LANE][0], f.spawn(LANE, list(SITES[LANE][0]), key)['key'], key)
        lane = [m['key'] for m in f.wild.values() if m['region'] == LANE]
        self.assertFalse({'alleyhound', 'tinbeetle', 'lanewarden'} & set(lane))
        self.assertFalse([m for m in f.wild.values() if m['region'] >= OUTDOORS])

    def test_night_and_dusk_keys(self):
        f = field(seed=4)
        at(f, 12)
        noon = [f.spawn(LANE, list(SITES[LANE][0]))['key'] for _ in range(400)]
        self.assertNotIn('murkrow', noon)
        self.assertNotIn('origrane', noon)
        at(f, 17)
        dusk = [f.spawn(LANE, list(SITES[LANE][0]))['key'] for _ in range(600)]
        self.assertIn('origrane', dusk)
        at(f, 23)
        night = [f.spawn(WASTE, list(SITES[WASTE][0])) for _ in range(300)]
        self.assertIn('clockowl', [m['key'] for m in night])

    def test_clockowl_only_on_the_tower_at_night(self):
        """评审 C8：钟表鸮只在夜里的旧信号塔一带，柿子巷白天不出。"""
        self.assertNotIn('clockowl', CHAPTER2_POOLS['柿子巷'])
        f = field(seed=5)
        for hour in (9, 12, 15):
            at(f, hour)
            for z in NEW:
                self.assertNotIn('clockowl', [f.spawn(z, list(SITES[z][0]))['key'] for _ in range(300)])
        at(f, 23)
        owls = [m for m in (f.spawn(WASTE, list(SITES[WASTE][0])) for _ in range(400)) if m['key'] == 'clockowl']
        self.assertTrue(owls)
        tx, ty = ZONES[WASTE]['night_perch']
        for m in owls:
            x, y = cell(m['home'])
            # 塔下 6 格以内，但不堵在塔门口（评审 C10）。
            self.assertLessEqual(max(abs(x-tx), abs(y-ty)), 6, (x, y))
            self.assertFalse(near_gate(WASTE, x, y, 3), (x, y))

    def test_venonat_outside_the_station_at_night(self):
        """评审 C8：毛球夜里在枫桥站外出现，白天不在枫桥镇。"""
        f = field(seed=6)
        at(f, 12)
        self.assertNotIn('venonat', [f.spawn(TOWNLET, list(SITES[TOWNLET][0]))['key'] for _ in range(300)])
        at(f, 23)
        bugs = [m for m in (f.spawn(TOWNLET, list(SITES[TOWNLET][0])) for _ in range(300)) if m['key'] == 'venonat']
        self.assertTrue(bugs)
        for m in bugs:
            x, y = cell(m['home'])
            self.assertLessEqual(max(abs(x-32), abs(y-15)), 6, (x, y))
            # 不堵在站门口，等级跟着小镇（评审 C10）。
            self.assertFalse(near_gate(TOWNLET, x, y, 3), (x, y))
            self.assertLessEqual(m['level'], ZONES[TOWNLET]['wild'][1])
        # 站外最多聚 PERCH_CAP 只。
        f.local[TOWNLET].clear()
        for _ in range(40):
            m = f.spawn(TOWNLET, list(SITES[TOWNLET][0]))
            f.local[TOWNLET][m['id']] = m
        self.assertLessEqual(sum(m['key'] == 'venonat' for m in f.local[TOWNLET].values()), PERCH_CAP)
        # 满员后重抽按正常权重，不会抽回夜行物种（评审 C12）。
        f.local[TOWNLET].clear()
        for _ in range(PERCH_CAP):
            m = f.spawn(TOWNLET, list(SITES[TOWNLET][0]), 'venonat')
            f.local[TOWNLET][m['id']] = m
        with mock.patch.object(f.eco, 'random', return_value=.1):
            keys = [f.spawn(TOWNLET, list(SITES[TOWNLET][0]))['key'] for _ in range(200)]
        self.assertNotIn('venonat', keys)
        common = POOLS[TOWNLET][0]
        self.assertGreater(keys.count(common), keys.count(POOLS[TOWNLET][6]))

    def test_lane_pool_has_seven_species(self):
        # 评审 C11：柿子巷七个保底位各不相同，稀有位是蒸汽蜗（不是好斗物种，可以进小镇）。
        lane = POOLS[LANE]
        self.assertEqual(7, len(set(lane)))
        self.assertEqual('steamsnail', lane[5])


class Encounters(Helpers, unittest.TestCase):
    def test_elites_and_boss(self):
        e14, e15 = SPOTS['elite14'], SPOTS['elite15']
        self.assertEqual((LANE, 'alleyhound', 12), (e14['z'], e14['form'], e14['level']))
        self.assertIn('饭盒', e14['hint'])
        self.assertEqual((WASTE, 'locoshell', 13), (e15['z'], e15['form'], e15['level']))
        self.assertIn('水垢', e15['hint'])
        for k in ('elite14', 'elite15'):
            for q in TRAILS[k]:
                self.assertTrue(route(center(32, 24), center(*q), SPOTS[k]['z'], True), (k, q))
        h = SPOTS['hound']
        self.assertEqual((WASTE, 'boss', 'lanewarden', 13), (h['z'], h['kind'], h['form'], h['level']))

    def test_feed_or_fight_the_hound(self):
        f = field()
        a = self.look(f, 'hound')
        self.assertNotIn('feed', [c for c, _ in a['buttons']])
        f.life.bags[0]['bread'] = 1
        self.do(f, 'hound', 'feed')
        self.assertIn('hound', f.flags)
        self.assertEqual(0, f.life.bags[0]['bread'])
        g = field()
        self.do(g, 'hound', 'fight')
        g.finish(0, 'A')
        self.assertIn('hound', g.flags)
        g.close_result(0)
        self.do(g, 'hound', 'befriend')
        self.assertEqual('lanewarden', g.books[0][-1]['form'])

    def test_coop_battles_only_offer_coop(self):
        for k, lv in (('switchyard', 12), ('tower_owl', 13)):
            self.assertEqual(lv, SPOTS[k]['level'])
            f = field()
            a = self.look(f, k)
            cmds = [c for c, _ in a['buttons']]
            self.assertIn('coop', cmds)
            self.assertNotIn('fight', cmds)
            # 单人：AI 同伴接第二席。
            f.act(0, 'resolve', [a['ticket'], 'coop'])
            trial = f.fights[0]
            self.assertIsInstance(trial, Trial)
            self.assertTrue(trial.coop)
            self.assertEqual([0, 1], trial.seats)
            self.assertTrue(trial.game.assist[1])
            f.finish(0, 'A')
            self.assertIn(k, f.flags)

    def test_coop_battle_with_a_friend(self):
        f = field(solo=False)
        a = self.look(f, 'switchyard')
        f.act(0, 'resolve', [a['ticket'], 'coop'])
        self.assertIsNotNone(f.invite)
        f.act(1, 'reply', [f.invite['ticket'], True])
        self.assertIs(f.fights[0], f.fights[1])
        self.assertFalse(f.fights[0].game.assist[1])
        f.fights[0].game.close()

    def test_friendly_match_has_no_badge(self):
        f = field()
        s = SPOTS['afeng']
        self.assertEqual((STATION, 'gym'), (s['z'], s['kind']))
        self.assertNotIn('badge', s)
        self.do(f, 'afeng', 'fight')
        coins = f.life.coins[0]
        f.finish(0, 'A')
        self.assertEqual(0, f.badge_count(0))
        self.assertEqual(coins+30, f.life.coins[0])

    def test_rematches_need_the_badge_and_pay_coins_only(self):
        for k, orig in (('tide_rematch', 'tide'), ('wind_rematch', 'wind')):
            self.assertEqual(12, SPOTS[k]['level'])
            self.assertNotIn('badge', SPOTS[k])
            f = field()
            f.players[0]['region'] = SPOTS[k]['z']
            self.assertNotIn(k, {s['id'] for s in f.view(0)['trip']['spots']})
            cleared_gym_staff(f,orig)
            self.do(f, orig, 'fight')
            f.finish(0, 'A')
            self.assertEqual(SPOTS[orig]['badge'], f.results[0]['badge'])
            f.close_result(0)
            badges = f.badge_count(0)
            coins = f.life.coins[0]
            self.do(f, k, 'fight')
            f.finish(0, 'A')
            self.assertEqual(badges, f.badge_count(0))
            self.assertEqual(coins+40, f.life.coins[0])
            self.assertIsNone(f.results[0]['badge'])
            f.close_result(0)
            # 首战和复赛用同一场地，每个玩家只看到自己的阶段。
            g = field(solo=False)
            g.seen[0][orig] = '胜利'
            g.players[1]['region'] = SPOTS[orig]['z']
            ids = {s['id'] for s in g.view(1)['trip']['spots']}
            self.assertIn(orig, ids)
            self.assertNotIn(k, ids)
            g.players[0]['region'] = SPOTS[orig]['z']
            own = {s['id'] for s in g.view(0)['trip']['spots']}
            self.assertIn(k, own)
            self.assertNotIn(orig, own)

    def test_friend_without_the_gym_gets_no_rematch_reward(self):
        """评审 C3：好友被邀进复赛，自己没赢过原道馆，就不记胜利、不发金币。"""
        g = field(solo=False)
        g.seen[0]['tide'] = '胜利'
        a = self.look(g, 'tide_rematch', 0)
        g.players[1].update(region=g.players[0]['region'], pos=list(g.players[0]['pos']))
        g.act(0, 'resolve', [a['ticket'], 'coop'])
        g.act(1, 'reply', [g.invite['ticket'], True])
        self.assertIs(g.fights[0], g.fights[1])
        coins = list(g.life.coins)
        g.finish(0, 'A')
        self.assertEqual(coins[0]+40, g.life.coins[0])
        self.assertEqual('胜利', g.seen[0]['tide_rematch'])
        self.assertEqual(coins[1], g.life.coins[1])
        self.assertNotEqual('胜利', g.seen[1].get('tide_rematch'))
        self.assertEqual(0, g.results[1]['coins'])
        self.assertIn('潮汐', g.results[1]['trial'])


class Evidence(Helpers, unittest.TestCase):
    def test_split_evidence_kept_per_person(self):
        """验收 1：一人读信，另一人能自由移动，证据按人保存。"""
        f = field(solo=False)
        a = self.look(f, 'old_mailbox', 0)
        self.assertEqual(['a', 'b'], [c for c, _ in a['buttons']])
        # 0 号开着报箱面板；1 号照样能走、能去售票窗口。
        p1 = f.players[1]
        p1.update(region=TOWNLET, pos=center(32, 24))
        f.act(1, 'interact', gate(TOWNLET, LANE))
        self.assertTrue(f.paths[1])
        before = list(p1['pos'])
        for _ in range(10):
            f.tick(.075)
        self.assertNotEqual(before, p1['pos'])
        self.assertIsNotNone(f.panel[0])
        f.act(0, 'resolve', [a['ticket'], 'a'])
        self.assertEqual(['mailbox'], f.ch2['evidence'][0])
        self.assertEqual([], f.ch2['evidence'][1])
        self.do(f, 'ticket_window', 'b', 1)
        self.assertEqual(['window'], f.ch2['evidence'][1])
        self.assertEqual(['mailbox'], f.view(0)['trip']['evidence'])
        # 交换前：两人凭各自那一半得出相反的结论。
        a = self.look(f, 'platform_bench', 0)
        self.assertIn('不要栗子了', a['text'])
        self.assertIn('回不来', a['text'])
        f.act(0, 'resolve', [a['ticket'], 'swap'])
        self.assertEqual([list(HALVES), list(HALVES)], f.ch2['evidence'])
        self.assertTrue(f.ch2['swapped'])

    def test_both_read_the_same_half(self):
        """评审 C2/C7：两人都只读了报箱，路标指向售票窗口；长椅的标记在交换前不会因为看了一眼就消失。"""
        f = field(solo=False)
        f.ch2['chestnut']['met'] = True
        a = self.look(f, 'platform_bench', 0)
        self.assertNotIn('swap', [c for c, _ in a['buttons']])
        self.assertFalse(f.ch2_done(0, 'platform_bench'))
        self.do(f, 'old_mailbox', 'a', 0)
        self.do(f, 'old_mailbox', 'a', 1)
        for i in (0, 1):
            self.assertEqual('ticket_window', f.ch2_goal_spot(i, 'evidence'))
            self.assertFalse(f.ch2_done(i, 'platform_bench'))
        f.players[0].update(region=STATION, pos=center(5, 7))
        self.assertEqual('ticket_window', f.view(0)['goal']['id'])
        self.do(f, 'ticket_window', 'a', 1)
        self.assertEqual('platform_bench', f.ch2_goal_spot(0, 'evidence'))
        self.assertTrue(f.ch2_done(1, 'platform_bench'))
        self.assertFalse(f.ch2_done(0, 'platform_bench'))

    def test_solo_reads_both_halves(self):
        """验收 2：单人读到一半时手记补齐另一半，两半的原文都在手记里。"""
        f = field()
        self.do(f, 'ticket_window', 'a')
        self.assertEqual(set(HALVES), set(f.ch2['evidence'][0]))
        log = '\n'.join(f.log[0])
        for row in chapter2.SEARCH:
            self.assertTrue(any(text in log for _, text in row[3]))
        self.assertTrue(any(text in log for _, text in chapter2.SEARCH[0][3]))
        self.assertIn('柿子巷', log)


class Letter(Helpers, unittest.TestCase):
    def test_letter_in_either_order_then_last_train_and_choice(self):
        for order in (('home', 'tower'), ('tower', 'home')):
            f = field()
            self.do(f, 'chestnut', 'meet')
            for page in order:
                if page == 'home':
                    self.do(f, 'ahe_mother', 'read')
                else:
                    a = self.look(f, 'letter_pile')
                    self.assertEqual([], a['buttons'])
                    self.do(f, 'tower_owl', 'coop')
                    f.finish(0, 'A')
                    f.close_result(0)
                    self.do(f, 'letter_pile', 'read')
            self.assertTrue(f.ch2['done'])
            log = '\n'.join(f.log[0])
            self.assertIn('我还在等它', log)
            # 末班车：傍晚才能陪它看。
            at(f, 14)
            self.assertNotIn('watch', [c for c, _ in self.look(f, 'chestnut')['buttons']])
            at(f, 18.2)
            self.do(f, 'chestnut', 'watch')
            self.assertEqual('watched', f.ch2['chestnut']['train'])
            f.tick(.1)
            self.assertEqual('watched', f.ch2['chestnut']['train'])
            at(f, 7)
            f.tick(.1)
            self.assertEqual('morning', f.ch2['chestnut']['train'])
            self.assertIn('chestnut_morning', self.ids(f, LANE))
            self.assertNotIn('chestnut', self.ids(f, STATION))

    def test_letter_before_meeting_the_cat(self):
        """评审 C1：没先和栗子打招呼就读完了信，之后也随时能补上招呼，目标不会卡在栗子身上。"""
        f = field()
        self.do(f, 'tower_owl', 'coop')
        f.finish(0, 'A')
        f.close_result(0)
        self.do(f, 'letter_pile', 'read')
        self.do(f, 'ahe_mother', 'read')
        self.assertTrue(f.ch2['done'])
        self.assertFalse(f.ch2['chestnut']['met'])
        at(f, 12)
        self.assertIn('meet', [c for c, _ in self.look(f, 'chestnut')['buttons']])
        at(f, 19)
        self.assertEqual(['meet', 'watch'], [c for c, _ in self.look(f, 'chestnut')['buttons']])
        self.do(f, 'chestnut', 'watch')
        self.assertTrue(f.ch2['chestnut']['met'])
        at(f, 8)
        f.tick(.05)
        self.do(f, 'chestnut_morning', 'follow')
        self.assertNotIn('chestnut', f.ch2_goals(0))
        f.players[0].update(region=LANE, pos=center(32, 24))
        self.assertNotEqual('chestnut', (f.view(0)['goal'] or {}).get('id'))
        # 存档里留下的旧状态（读完信、选完了，却没 met）也不卡。
        g = field()
        g.ch2['pages'].update(home=True, tower=True)
        g.ch2['done'] = True
        g.ch2['chestnut'].update(train='chosen', choice='afeng')
        self.assertNotIn('chestnut', g.ch2_goals(0))

    def test_mother_without_any_lead_just_chats(self):
        f = field()
        a = self.look(f, 'ahe_mother')
        self.assertEqual([], a['buttons'])
        self.assertNotIn('看病', a['text'])

    def morning(self, solo=True):
        f = field(solo=solo)
        f.ch2['pages'].update(home=True, tower=True)
        f.ch2['done'] = True
        f.ch2['chestnut'].update(met=True, train='morning')
        return f

    def test_follow_shows_in_the_follower_slot(self):
        f = self.morning(solo=False)
        self.do(f, 'chestnut_morning', 'follow', 1)
        self.assertEqual(('chosen', 'follow', 1), tuple(f.ch2['chestnut'][k] for k in ('train', 'choice', 'seat')))
        for i in (0, 1):
            trip = f.view(i)['trip']
            self.assertEqual(['platcat', 1], trip['escort'])
            self.assertEqual(['platcat', 1], trip['follower'])
            self.assertIn('纪念册', f.log[i][-1])
            self.assertIn('chestnut', f.seen[i])
        # 不占队伍：伙伴册里没有多一只站台猫。
        self.assertFalse([b for b in f.books[1] if b['key'] == 'platcat'])
        self.assertNotIn('chestnut', self.ids(f, STATION))

    def test_cat_and_pup_follow_different_people(self):
        """评审 C6：联机时栗子跟着 1 号、小枫跟着 0 号，两只都画在各自的人身边。"""
        f = self.morning(solo=False)
        self.do(f, 'chestnut_morning', 'follow', 1)
        f.ch1['lost'].update(pup='escort', seat=0)
        for i in (0, 1):
            trip = f.view(i)['trip']
            self.assertEqual([['mapleling', 0], ['platcat', 1]], trip['escorts'])
        # 同一个人身边只留一位：送小枫的时候优先小枫。
        f.ch1['lost']['seat'] = 1
        self.assertEqual([['mapleling', 1]], f.view(0)['trip']['escorts'])

    def test_move_in_with_afeng(self):
        f = self.morning()
        self.do(f, 'chestnut_morning', 'afeng')
        self.assertEqual('afeng', f.ch2['chestnut']['choice'])
        self.assertIsNone(f.view(0)['trip']['escort'])
        self.assertIn('阿枫', self.look(f, 'chestnut')['text'])


class Saves(Helpers, unittest.TestCase):
    def room(self, folder):
        r = Room()
        r.path = Path(folder)/'CH2SAVE0.gz'
        r.tokens = ['Alice', 'Bob']
        g = r.game
        g.explore = True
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

    def test_choice_and_evidence_survive_a_reload(self):
        """验收 3：栗子的去留重连后不变；证据按人保存。"""
        with tempfile.TemporaryDirectory() as folder:
            r = self.room(folder)
            f = r.game.field
            f.ch2['evidence'] = [['mailbox'], ['window']]
            f.ch2['pages'].update(home=True, tower=True)
            f.ch2['done'] = True
            f.ch2['chestnut'].update(met=True, train='chosen', choice='follow', seat=1)
            saves.checkpoint(r)
            raw = json.loads(gzip.decompress(r.path.read_bytes()))
            self.assertEqual(2, raw['version'])
            self.assertEqual('follow', raw['chapter2']['chestnut']['choice'])
            back = self.restored(r)
            self.assertEqual(f.ch2, back.ch2)
            self.assertEqual(['platcat', 1], back.view(0)['trip']['escort'])
            # 掉线再回来：随行的还是原来那位的栗子。
            back.set_presence([False, True])
            back.tick(.1)
            back.set_presence([False, False])
            self.assertEqual(1, back.ch2['chestnut']['seat'])

    def test_old_and_bad_saves(self):
        with tempfile.TemporaryDirectory() as folder:
            r = self.room(folder)
            saves.checkpoint(r)
            raw = json.loads(gzip.decompress(r.path.read_bytes()))
            raw.pop('chapter2')
            r.path.write_bytes(gzip.compress(json.dumps(raw).encode()))
            self.assertEqual(fresh_state(), self.restored(r).ch2)
            # 坏数据：选了同行却没读完信、证据里混进怪东西。
            raw['chapter2'] = {'chestnut': {'train': 'chosen', 'choice': 'follow', 'seat': 'x'},
                               'evidence': [['mailbox', 'bogus'], 7], 'pages': [], 'done': True}
            r.path.write_bytes(gzip.compress(json.dumps(raw).encode()))
            back = self.restored(r)
            self.assertEqual([['mailbox'], []], back.ch2['evidence'])
            self.assertIsNone(back.ch2['chestnut']['choice'])
            self.assertFalse(back.ch2['done'])

    def test_nothing_escapes(self):
        """站到每个地点跟前，用真的面板票据把出现过的按钮都按一遍，剧情处理确实跑到了；
        再直接拿乱填的命令和坏状态去敲公开入口，都不往外抛（评审 C4）。"""
        calls = []
        real = chapter2.ChapterTwo._ch2_resolve

        def spy(f, *a):
            calls.append(a[:2])
            return real(f, *a)
        keys = sorted(STORY | {'hound', 'switchyard', 'tower_owl', 'afeng', 'tide_rematch'})
        with mock.patch.object(chapter2.ChapterTwo, '_ch2_resolve', spy):
            for solo in (True, False):
                f = field(solo=solo)
                for hour in (12, 19, 19, 8):
                    at(f, hour)
                    f.tick(.05)
                    for i in ((0,) if solo else (0, 1)):
                        for k in keys:
                            p, s = f.players[i], f.nearest(i, k) or SPOTS[k]
                            p.update(region=s['z'], pos=center(s['x'], s['y']))
                            f.panel[i] = None
                            f.act(i, 'site', k)
                            a = f.view(i)['trip']['point']
                            for cmd, _ in (a or {}).get('buttons', []):
                                f.act(i, 'site', k)
                                a = f.view(i)['trip']['point']
                                if a:
                                    f.act(i, 'resolve', [a['ticket'], cmd])
                                for n in (0, 1):
                                    if f.fights[n]:
                                        f.finish(n, 'A')
                                    f.close_result(n)
        hit = set(calls)
        for row in [(0, 'chestnut'), (0, 'old_mailbox'), (1, 'platform_bench'), (0, 'letter_pile'),
                    (0, 'ahe_mother'), (0, 'chestnut_morning')]:
            self.assertIn(row, hit)
        f = field()
        with self.assertLogs(level='ERROR'):
            for bad in (None, 'x', {'chestnut': 3}, None):
                for k in keys:
                    for cmd in ('meet', 'a', 'swap', 'read', 'watch', 'follow', 'bogus', None, 3):
                        f.ch2_resolve(0, k, cmd)
                        f.ch2_feed(0, k)
                        f.ch2_panel(0, k, 1)
                f.ch2['pages'] = bad
                f.ch2['chestnut'] = bad
        f = field()
        f.ch2['chestnut'] = None
        f.ch2['evidence'] = 'x'
        f.tick(.1)
        f.view(0)
        self.assertEqual(fresh_state(), f.ch2)
        f.load_ch2({'chestnut': 5, 'evidence': None, 'pages': {'home': 'yes'}})
        self.assertEqual(fresh_state(), f.ch2)


class Goals(Helpers, unittest.TestCase):
    def test_goals_follow_chapter_two(self):
        f = field()
        f.players[0].update(region=LANE, pos=center(32, 24))
        self.assertEqual('chestnut', f.view(0)['goal']['id'])
        self.do(f, 'chestnut', 'meet')
        f.players[0].update(region=STATION, pos=center(5, 7))
        self.assertEqual('old_mailbox', f.view(0)['goal']['id'])
        f.players[0].update(region=Z('tide_town'), pos=center(32, 24))
        self.assertEqual('tide', f.view(0)['goal']['id'])


class Text(unittest.TestCase):
    """验收 4：第二章的所有文本不含「实验」「联盟」「失踪」。"""

    def texts(self):
        out = [(ROOT/'tools/prologue/chapter2.py').read_text()]
        out += [(ROOT/p).read_text() for p in ('data/i18n/chapter2.json', 'data/chapter2/creatures.json')]
        ch2_rooms = {'room.maple_station', 'room.signal_tower', 'room.lane_seven'}
        out += [json.dumps(r, ensure_ascii=False) for r in ROOM_TABLE if r[0] in ch2_rooms]
        out += [json.dumps(FURNITURE[n], ensure_ascii=False) for n, r in enumerate(ROOM_TABLE) if r[0] in ch2_rooms]
        out += [NAMES[z] for z in NEW]
        keys = [k for k, s in SPOTS.items() if s['z'] in NEW + (STATION, TOWER, HOME7)] + ['tide_rematch', 'wind_rematch']
        for k in keys:
            out.append(json.dumps(SPOTS[k], ensure_ascii=False))
            for table in (journey.TRAIL_TEXT, journey.DETAIL, journey.AFTER, journey.CLUES):
                out.append(json.dumps(table.get(k, ''), ensure_ascii=False))
        f = field()
        for k in sorted(STORY):
            f.panel[0] = (k, 1)
            out.append(json.dumps(f.ch2_panel(0, k, 1), ensure_ascii=False))
        # 评审 C9：图鉴档案、分头取证读到的两半线索、物种名、客户端里画出来的字也要查。
        out += [(ROOT/'data/identity'/(k+'.json')).read_text() for k in CHAPTER2_ORIGINAL]
        out.append(json.dumps(story.SEARCH, ensure_ascii=False))
        forms = set(CHAPTER2_SPECIES) | set(CHAPTER2_EVOLVED.values())
        out += [v[0] + v[3] for v in CHAPTER2_SPECIES.values()] + [FORMS[k] for k in sorted(forms)]
        # 客户端整份扫：唯一的例外是家乡研究所里早就有的家具「实验台」，它不是第二章的字。
        for js in sorted((ROOT/'tools/prologue/web').glob('*.js')):
            out.append(js.read_text().replace("'实验台'", ''))
        return out

    def test_no_banned_words(self):
        texts = self.texts()
        self.assertGreater(len(texts), 20)
        for text in texts:
            for word in BANNED:
                self.assertNotIn(word, text)

    def test_scan_covers_identity_search_names_and_client(self):
        """扫描面要真的盖到这几处：随便往一处塞个禁词，扫描就能抓到。"""
        joined = '\n'.join(self.texts())
        for probe in (chapter2.SEARCH[1][3][0][1], '道岔附近', FORMS['lanewarden'], 'trip?.escorts',
                      '"family_id": "clockowl"', "case 'rails'"):
            self.assertIn(probe, joined)

    def test_chestnut_and_lamplight_lines_do_not_echo(self):
        """栗子等了三年，小灯等了十年：两条线不用同一句台词互相呼应。"""
        mine = (ROOT/'tools/prologue/chapter2.py').read_text()
        self.assertNotIn('小灯', mine)
        self.assertNotIn('十年', mine)
        lamp = set(re.findall(r'[一-鿿]{6,}', ''.join(journey.LAMP) + journey.LAMP_END))
        self.assertFalse([s for s in lamp if s in mine])


if __name__ == '__main__':
    unittest.main()
