"""枫桥双人道馆：单人由 AI 接第二席、双人两人都出牌；徽章、回程票、站台长椅劲敌战和存档。

地图分支还没把 room.maple_gym / maple_bridge 画出来时，用补丁把三处地点临时放进潮汐镇。
"""
import gzip
import json
import tempfile
import unittest
from unittest.mock import patch

import saves
from encounter import member
from field_data import FAMILY
from journey import SPOTS, MAPLE_GYM, install_maple
from regions import REGION_INDEX
from trials import Trial, TWINS, coop_budget
from wild import Field, center
from test_saves import room, restored
from test_chapter1_world import cleared_gym_staff

# 临时地点：都放在潮汐镇出生点附近（测试夹具，不是正式布局）。
FIXTURE_PLACES = {'maple': ('tide_town', 30, 26), 'ticket_booth': ('tide_town', 34, 26),
                  'station_bench': ('tide_town', 36, 24)}


class MapleFixture(unittest.TestCase):
    def setUp(self):
        self.spots = patch.dict(SPOTS)
        self.spots.start()
        self.addCleanup(self.spots.stop)
        if 'room.maple_gym' not in REGION_INDEX or 'maple' not in SPOTS:
            for key in ('maple', 'ticket_booth', 'station_bench'):
                SPOTS.pop(key, None)
            self.assertEqual(['maple', 'ticket_booth', 'station_bench'], install_maple(FIXTURE_PLACES))

    def field(self, solo=False):
        f = Field([dict(partner=0, name='小林'), dict(partner=1, name='小岚')], solo, seed=1)
        for i in (0,1):cleared_gym_staff(f,'maple',i)
        return f

    def panel(self, f, key, i=0):
        # 先看完上一场的战果。
        for n in (0, 1):
            if f.results[n]:
                f.close_result(n)
        p = f.players[i]
        s = SPOTS[key]
        p['region'] = s['z']
        p['pos'] = center(s['x'], s['y'])
        f.panel[i] = None
        f.act(i, 'site', key)
        return f.view(i)['trip']['point']

    def press(self, f, key, cmd, i=0):
        a = self.panel(f, key, i)
        self.assertIn(cmd, [c for c, _ in a['buttons']], a)
        f.act(i, 'resolve', [a['ticket'], cmd])
        return a

    def two_badges(self, f, i=0):
        for k in ('tide', 'wind'):
            f.seen[i][k] = '胜利'
        f.refresh_caps(i)

    def win_gym(self, f, solo):
        self.press(f, 'maple', 'coop')
        if not solo:
            f.act(1, 'reply', [f.invite['ticket'], True])
        trial = f.fights[0]
        f.finish(0, 'A')
        return trial


class Challenge(MapleFixture):
    def test_content(self):
        s = SPOTS['maple']
        self.assertEqual(('gym', 'emberstag', 12, '枫叶徽章'), (s['kind'], s['form'], s['level'], s['badge']))
        self.assertEqual(['nestkeeper', 'tapwren'], s['bench'])
        self.assertEqual(10, s['bench_level'])
        self.assertTrue(s['duo'])
        for k in ('ticket_booth', 'station_bench'):
            self.assertEqual('hook', SPOTS[k]['kind'])
        self.assertEqual(MAPLE_GYM['power'], s['power'])

    def test_solo_ai_takes_second_seat(self):
        f = self.field(solo=True)
        a = self.panel(f, 'maple')
        cmds = [c for c, _ in a['buttons']]
        self.assertIn('coop', cmds)
        self.assertNotIn('fight', cmds)
        self.assertIn('两个人吃饭才香', a['text'])
        # 绕过面板直接要求独自挑战，也会被改成两人一起。
        f.panel[0] = None
        f.request(0, 'maple', False)
        trial = f.fights[0]
        self.assertIsInstance(trial, Trial)
        self.assertIs(trial, f.fights[1])
        self.assertEqual([0, 1], trial.seats)
        self.assertTrue(trial.coop)
        spec = trial.game.spec
        self.assertTrue(spec['solo'])
        self.assertTrue(spec['coop'])
        # 两名训练家对双胞胎：阿穗、阿麦各出一只，场上抢便当（gym_rules.gd 的 bento）。
        self.assertEqual(2, len(spec['opponents']))
        self.assertEqual(4, len(spec['parties']))
        self.assertEqual('bento', spec['gym'])
        lead, partner = (spec['parties'][n][0] for n in (2, 3))
        self.assertEqual((FAMILY['emberstag'], 12), (lead['family'], lead['level']))
        self.assertEqual(FAMILY['mapleling'], partner['family'])
        self.assertAlmostEqual(coop_budget(MAPLE_GYM, MAPLE_GYM['power']) * TWINS['maple']['health'][0], lead['health'])
        self.assertIs(False, spec['partner_cards'])
        self.assertEqual('grass', spec['terrain'])
        # 第二席由 AI 托管：已加载、已挂载、assist 打开。
        self.assertEqual([False, True], trial.game.assist)
        self.assertEqual([False, True], trial.game.meta['mounted'])
        # 第二席的出牌不会被当成玩家的输入。
        f.finish(0, 'retreat')
        self.assertIsNone(f.fights[0])
        self.assertNotIn('maple', f.busy_sites)

    def test_two_players_both_play(self):
        f = self.field()
        a = self.panel(f, 'maple')
        self.assertIn('邀请好友一起挑战', [b for _, b in a['buttons']])
        f.act(0, 'resolve', [a['ticket'], 'coop'])
        self.assertIsNone(f.fights[0])
        self.assertEqual('maple', f.invite['id'])
        f.act(1, 'reply', [f.invite['ticket'], True])
        trial = f.fights[0]
        self.assertIs(trial, f.fights[1])
        self.assertFalse(trial.game.spec['solo'])
        self.assertEqual([False, False], trial.game.assist)
        # 两位玩家的出牌都进到裁判的收件箱。
        trial.game.meta['count'] = 0
        card = dict(card_id='tackle', target={'side': 'b1'})
        f.act(0, 'card', card)
        f.act(1, 'card', card)
        self.assertEqual([0, 1], [c['seat'] for c in trial.game.inbox])

    def test_friend_offline_falls_back_to_ai(self):
        f = self.field()
        f.set_presence([False, True])
        self.press(f, 'maple', 'coop')
        trial = f.fights[0]
        self.assertIsInstance(trial, Trial)
        self.assertEqual([False, True], trial.game.assist)


class Badge(MapleFixture):
    def test_badge_counts_and_cap_rises(self):
        f = self.field(solo=True)
        self.two_badges(f)
        self.assertEqual((2, 13), (f.badge_count(0), f.level_cap(0)))
        f.books[0].append(member('charmander', 13, 0, cap=13))
        self.assertIsNone(f.books[0][-1]['next'])
        self.win_gym(f, solo=True)
        self.assertEqual((3, 16), (f.badge_count(0), f.level_cap(0)))
        self.assertIsNotNone(f.books[0][-1]['next'])
        f.close_result(0)
        trip = f.view(0)['trip']
        self.assertIn('枫叶徽章', trip['badges'])
        page = next(p for p in trip['keepsakes'] if p['id'] == 'maple_badge')
        self.assertEqual('第一枚双人徽章', page['title'])
        self.assertIn('小岚', page['text'])
        self.assertTrue(any('获得枫叶徽章' in line for line in f.log[0]))
        self.assertTrue(any('第一枚双人徽章' in line for line in f.log[0]))
        # AI 同伴也是操作方，同样记下这一场。
        self.assertEqual('胜利', f.seen[1]['maple'])
        self.assertEqual(1, f.stats[0]['coops'])
        # 复赛不再发徽章，也不重复写纪念册。
        self.win_gym(f, solo=True)
        self.assertEqual(3, f.badge_count(0))
        self.assertEqual(1, sum(p['id'] == 'maple_badge' for p in f.keepsakes[0]))
        # 单人时 AI 劲敌不拿纪念页（评审 R7）。
        self.assertFalse(any(p['id'] == 'maple_badge' for p in f.keepsakes[1]))

    def test_both_players_get_the_badge(self):
        f = self.field()
        self.win_gym(f, solo=False)
        for i in (0, 1):
            self.assertEqual(1, f.badge_count(i))
            self.assertTrue(f.keepsake(i, 'maple_badge'))
        self.assertIn('小林', f.keepsake(1, 'maple_badge')['text'])

    def test_loss_gives_nothing(self):
        f = self.field(solo=True)
        self.press(f, 'maple', 'coop')
        f.finish(0, 'B')
        self.assertEqual(0, f.badge_count(0))
        self.assertIsNone(f.keepsake(0, 'maple_badge'))


class Ticket(MapleFixture):
    def test_ticket_only_after_badge(self):
        f = self.field(solo=True)
        a = self.panel(f, 'ticket_booth')
        self.assertNotIn('ticket', [c for c, _ in a['buttons']])
        self.assertIn('回程票', a['text'])
        f.claim_ticket(0)
        self.assertIsNone(f.keepsake(0, 'return_ticket'))
        self.win_gym(f, solo=True)
        self.press(f, 'ticket_booth', 'ticket')
        page = f.keepsake(0, 'return_ticket')
        self.assertEqual('六点十分的回程票', page['title'])
        self.assertTrue(f.want_save)
        a = self.panel(f, 'ticket_booth')
        self.assertNotIn('ticket', [c for c, _ in a['buttons']])
        f.claim_ticket(0)
        self.assertEqual(1, sum(p['id'] == 'return_ticket' for p in f.keepsakes[0]))
        # 拿到回程票后，售票处在地图和指引里算完成（评审 R6）。
        f.players[0]['region'] = SPOTS['ticket_booth']['z']
        booth = next(x for x in f.trip_view(0)['spots'] if x['id'] == 'ticket_booth')
        self.assertTrue(booth['done'])

    def test_ticket_is_per_player(self):
        f = self.field()
        self.win_gym(f, solo=False)
        self.press(f, 'ticket_booth', 'ticket', 1)
        self.assertTrue(f.keepsake(1, 'return_ticket'))
        self.assertIsNone(f.keepsake(0, 'return_ticket'))


class Bench(MapleFixture):
    def test_bench_waits_for_badge(self):
        f = self.field(solo=True)
        a = self.panel(f, 'station_bench')
        self.assertNotIn('bench', [c for c, _ in a['buttons']])

    def test_solo_bench_duel_recorded(self):
        f = self.field(solo=True)
        self.win_gym(f, solo=True)
        a = self.press(f, 'station_bench', 'bench')
        self.assertIn('小岚', a['text'])
        trial = f.fights[0]
        self.assertTrue(trial.duel)
        self.assertEqual('bench_duel', trial.site['id'])
        self.assertTrue(trial.game.spec['solo'])
        f.finish(0, 'A')
        page = f.keepsake(0, 'bench_duel')
        self.assertEqual('站台长椅的劲敌战', page['title'])
        self.assertEqual(('胜利', [1, 0, 0]), (page['first'], page['tally']))
        self.assertEqual(1, f.stats[0]['duels'])
        # AI 劲敌那一侧记的是它自己的胜负。
        self.assertEqual([0, 1, 0], f.keepsake(1, 'bench_duel')['tally'])
        # 再比一场输了：第一场仍是胜利，累计战绩如实更新。
        self.press(f, 'station_bench', 'bench')
        f.finish(0, 'B')
        page = f.keepsake(0, 'bench_duel')
        self.assertEqual(('胜利', '落败', [1, 1, 0]), (page['first'], page['last'], page['tally']))
        self.assertIn('2 场：1 胜 1 负 0 平', page['text'])

    def test_two_player_bench_duel_real_result(self):
        f = self.field()
        self.win_gym(f, solo=False)
        self.press(f, 'station_bench', 'bench')
        self.assertEqual('站台长椅的劲敌战', f.invite['name'])
        f.act(1, 'reply', [f.invite['ticket'], True])
        trial = f.fights[0]
        self.assertEqual('bench_duel', trial.site['id'])
        self.assertIn('bench_duel', f.busy_sites)
        # 对战中长椅不再接受新的约战。
        added = []
        self.assertIn('热闹', f.hook_text(0, 'station_bench', lambda cmd, label: added.append(cmd)))
        self.assertEqual([], added)
        f.finish(0, 'B')
        self.assertEqual('落败', f.keepsake(0, 'bench_duel')['first'])
        self.assertEqual('胜利', f.keepsake(1, 'bench_duel')['first'])
        self.assertEqual((0, 1), (f.stats[0]['wins'], f.stats[0]['losses']))

    def test_errors_and_retreats_are_not_recorded(self):
        f = self.field(solo=True)
        self.win_gym(f, solo=True)
        for outcome in ('error', 'retreat'):
            self.press(f, 'station_bench', 'bench')
            f.finish(0, outcome)
        self.assertIsNone(f.keepsake(0, 'bench_duel'))


class Saves(MapleFixture):
    def test_round_trip(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            cleared_gym_staff(f,'maple')
            self.two_badges(f)
            self.win_gym(f, solo=False)
            self.press(f, 'ticket_booth', 'ticket')
            self.press(f, 'station_bench', 'bench')
            f.act(1, 'reply', [f.invite['ticket'], True])
            f.finish(0, 'A')
            r.save()
            back = restored(r.path).game.field
            self.assertEqual(f.keepsakes, back.keepsakes)
            self.assertEqual(3, back.badge_count(0))
            self.assertEqual(16, back.level_cap(0))
            self.assertEqual(['maple_badge', 'return_ticket', 'bench_duel'],
                             [p['id'] for p in back.keepsakes[0]])
            # 读档后再比一场，累计接着算。
            self.press(back, 'station_bench', 'bench')
            back.act(1, 'reply', [back.invite['ticket'], True])
            back.finish(0, 'draw')
            self.assertEqual([1, 0, 1], back.keepsake(0, 'bench_duel')['tally'])
            # 读档后售票处不会再发一张。
            a = self.panel(back, 'ticket_booth')
            self.assertNotIn('ticket', [c for c, _ in a['buttons']])

    def test_old_save_without_keepsakes(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            r.save()
            v = json.loads(gzip.decompress(r.path.read_bytes()))
            self.assertIn('keepsakes', v['data'])
            del v['data']['keepsakes']
            r.path.write_bytes(gzip.compress(json.dumps(v).encode()))
            back = restored(r.path).game.field
            self.assertEqual([[], []], back.keepsakes)
            # 坏数据不会让读档崩掉：只留格式正确的页。
            v['data']['keepsakes'] = [[{'id': 'x', 'title': 't', 'text': 'ok'}, 'junk', {'id': 3}], 'junk', []]
            r.path.write_bytes(gzip.compress(json.dumps(v).encode()))
            back = restored(r.path).game.field
            self.assertEqual([[{'id': 'x', 'title': 't', 'text': 'ok'}], []], back.keepsakes)
            # 坏的 tally 也能接着记。
            back.keepsakes[0].append({'id': 'bench_duel', 'title': 't', 'text': 'x', 'tally': ['a', None]})
            back.bench_result(0, 'victory')
            self.assertEqual([1, 0, 0], back.keepsake(0, 'bench_duel')['tally'])
            back.keepsake(0, 'bench_duel')['tally'] = 7
            back.bench_result(0, 'draw')
            self.assertEqual([0, 0, 1], back.keepsake(0, 'bench_duel')['tally'])


if __name__ == '__main__':
    unittest.main()
