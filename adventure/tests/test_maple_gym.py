"""枫桥双人道馆：单人由 AI 接第二席、双人两人都出牌；徽章和存档。

地图分支还没把 room.maple_gym / maple_bridge 画出来时，用补丁把道馆临时放进潮汐镇。
"""
import gzip
import json
import tempfile
import unittest
from unittest.mock import patch

from rooms import saves
from battle.encounter import member
from creatures.field_data import FAMILY
from field.journey import SPOTS, MAPLE_GYM, install_maple
from world.regions import REGION_INDEX
from battle.trials import Trial, TWINS, coop_budget
from field.wild import Field, center
from test_saves import room, restored
from test_chapter1_world import cleared_gym_staff

# 临时地点：都放在潮汐镇出生点附近（测试夹具，不是正式布局）。
FIXTURE_PLACES = {'maple': ('tide_town', 30, 26)}


class MapleFixture(unittest.TestCase):
    def setUp(self):
        self.spots = patch.dict(SPOTS)
        self.spots.start()
        self.addCleanup(self.spots.stop)
        if 'room.maple_gym' not in REGION_INDEX or 'maple' not in SPOTS:
            SPOTS.pop('maple', None)
            self.assertEqual(['maple'], install_maple(FIXTURE_PLACES))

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
        self.assertEqual(('crimsonhart', 12), (lead['family'], lead['level']))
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



class Saves(MapleFixture):
    def test_round_trip(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            cleared_gym_staff(f,'maple')
            self.two_badges(f)
            self.win_gym(f, solo=False)
            # 旧存档里站台长椅的纪念页原样留着。
            f.keep(0, 'bench_duel', '站台长椅的劲敌战', '第一场：胜利。', first='胜利', last='胜利', tally=[1, 0, 0])
            r.save()
            back = restored(r.path).game.field
            self.assertEqual(f.keepsakes, back.keepsakes)
            self.assertEqual(3, back.badge_count(0))
            self.assertEqual(16, back.level_cap(0))
            self.assertEqual(['maple_badge', 'bench_duel'],
                             [p['id'] for p in back.keepsakes[0]])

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


if __name__ == '__main__':
    unittest.main()
