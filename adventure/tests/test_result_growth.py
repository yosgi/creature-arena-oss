"""战后结算的逐只成长清单：谁拿了经验、谁升级、谁进化、谁卡在等级上限。"""
import unittest

from battle.encounter import member, reward, curve
from creatures.growth import BENCH_SHARE, scaled_xp, SPECIES
from field.journey import NO_XP, share_rule
from field.wild import Field, LINES, HOME


def party(f, i, mons):
    f.books[i] = mons
    f.party[i] = list(range(len(mons)))
    f.players[i]['slot'] = 0
    f.players[i]['lead'] = mons[0]['form']


class ResultGrowth(unittest.TestCase):
    def setUp(self):
        self.f = Field([dict(partner=0), dict(partner=1)], False, seed=7)
        self.ident = max(self.f.wild) - 1
        for p in self.f.players:
            p['pos'] = HOME.copy()

    def wild_win(self, i=0):
        f = self.f
        foe = dict(f.wild[self.ident])
        f.act(i, 'challenge', self.ident)
        self.assertTrue(f.fights[i])
        f.finish(i, 'victory')
        return foe, f.results[i]

    def test_wild_rows_bench_cap_and_evolution(self):
        f = self.f
        # 0 号离进化（Lv.5）只差 1 点经验；1 号在队里没上场；2 号已到 0 枚徽章的上限 Lv.10。
        lead = member('charmander', 4, 9)
        lead['xp'] = curve('charmander')[4] - 1
        party(f, 0, [lead, member('squirtle', 3, 9), member('bulbasaur', 10, 9, cap=10)])
        bench_before = f.books[0][1]
        foe, res = self.wild_win()
        rows = res['growth']
        self.assertEqual([r['slot'] for r in rows], [0, 1, 2])
        top, bench, full = rows
        # 领队：上场、升到 Lv.5、进化。
        self.assertTrue(top['lead'] and top['fought'])
        self.assertEqual((top['old'], top['form'], top['prior'], top['level']), ('charmander', 'charmeleon', 4, 5))
        self.assertTrue(top['levelled'] and top['evolved'])
        self.assertEqual(f.books[0][0]['form'], 'charmeleon')
        self.assertEqual(f.players[0]['lead'], 'charmeleon')
        # 没上场：拿跟队经验，正好是 reward(share=BENCH_SHARE) 的结果，且少于全额。
        self.assertFalse(bench['fought'])
        expect = reward(bench_before, foe, LINES['squirtle'], 10, BENCH_SHARE)
        self.assertEqual(f.books[0][1], expect)
        self.assertEqual(bench['gained'], expect['xp'] - bench_before['xp'])
        base = SPECIES.get(foe['key'], (None, 50 + 5 * foe['rank']))[1]
        self.assertGreater(bench['gained'], 0)
        self.assertLessEqual(bench['gained'], scaled_xp(base, foe['level'], 3))
        # 上限：不加经验，标出 capped，并提示要徽章。
        self.assertEqual(full['gained'], 0)
        self.assertTrue(full['capped'])
        self.assertFalse(full['levelled'])
        self.assertIn('徽章', res['capHint'])
        self.assertEqual(res['cap'], 10)
        # 经验条数据：之前/之后的经验、本级起点、升级所需。
        self.assertEqual(top['bar'][0], lead['xp'])
        self.assertEqual(top['bar'][3], f.books[0][0]['xp'])
        self.assertEqual(top['bar'][4], curve('charmander')[4])
        self.assertIsNone(full['bar'][5])
        self.assertEqual(res['rule'], share_rule())
        self.assertIn('跟队经验', res['rule'])
        # 旧字段保持原样。
        self.assertEqual(res['after']['form'], 'charmeleon')
        self.assertEqual(res['teammates'], [])

    def test_no_cap_hint_when_nobody_capped(self):
        party(self.f, 0, [member('charmander', 2, 9)])
        _, res = self.wild_win()
        self.assertEqual(res['capHint'], '')
        self.assertFalse(res['growth'][0]['capped'])

    def test_idempotent_view_and_finish(self):
        f = self.f
        party(f, 0, [member('charmander', 3, 9), member('squirtle', 3, 9)])
        _, res = self.wild_win()
        books = [dict(m) for m in f.books[0]]
        first = f.view(0)
        # 再看一次（重连、重绘）是同一份结算；重复结束对战不会再发经验。
        self.assertEqual(f.view(0), first)
        self.assertEqual(first['id'], res['id'])
        f.finish(0, 'victory')
        self.assertEqual(f.books[0], books)
        self.assertIs(f.results[0], res)
        f.act(0, 'ok', None)
        self.assertIsNone(f.results[0])
        self.assertEqual(f.books[0], books)
        # 下一场是新的编号。
        self.ident -= 1
        _, again = self.wild_win()
        self.assertNotEqual(again['id'], res['id'])

    def test_loss_has_empty_list_and_reason(self):
        f = self.f
        party(f, 0, [member('charmander', 3, 9), member('squirtle', 3, 9)])
        books = [dict(m) for m in f.books[0]]
        f.act(0, 'challenge', self.ident)
        f.finish(0, 'loss')
        res = f.results[0]
        self.assertEqual(res['growth'], [])
        self.assertEqual(res['rule'], NO_XP['loss'])
        self.assertEqual(f.books[0], books)

    def test_coop_seats_get_their_own_lists(self):
        f = self.f
        party(f, 0, [member('charmander', 3, 9), member('squirtle', 3, 9)])
        party(f, 1, [member('pichu', 3, 9), member('eevee', 3, 9), member('mareep', 3, 9)])
        f.begin_trial(0, 'tide', True)
        trial = f.fights[0]
        self.assertIs(f.fights[1], trial)
        trial.used[1].add(1)
        f.finish(0, 'A')
        a, b = f.results
        self.assertNotEqual(a['id'], b['id'])
        self.assertEqual([(r['key'], r['fought']) for r in a['growth']], [('charmander', True), ('squirtle', False)])
        self.assertEqual([(r['key'], r['fought']) for r in b['growth']],
                         [('pichu', True), ('eevee', True), ('mareep', False)])
        for i, res in enumerate(f.results):
            for r in res['growth']:
                self.assertEqual(f.books[i][r['slot']]['xp'] - r['bar'][0], r['gained'])
                self.assertGreater(r['gained'], 0)
        # 一边关掉结算不影响另一边。
        f.act(0, 'ok', None)
        self.assertIsNone(f.results[0])
        self.assertIs(f.results[1], b)

    def test_duel_gives_no_xp_and_says_why(self):
        f = self.f
        party(f, 0, [member('charmander', 3, 9)])
        party(f, 1, [member('pichu', 3, 9)])
        books = [[dict(m) for m in b] for b in f.books]
        f.begin_trial(0, 'duel', True)
        f.finish(0, 'A')
        for res in f.results:
            self.assertEqual(res['growth'], [])
            self.assertEqual(res['rule'], NO_XP['duel'])
        self.assertEqual([[dict(m) for m in b] for b in f.books], books)


if __name__ == '__main__':
    unittest.main()
