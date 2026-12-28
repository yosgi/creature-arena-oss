"""The growth list after a battle: who got experience, who levelled up, who evolved and who is at
the cap.
"""
import unittest

from battle.encounter import curve, member, reward
from creatures.field_data import LINES
from creatures.growth import BENCH_SHARE, SPECIES, scaled_xp
from field.rewards import NO_XP, share_rule
from field.wild import Field
from world.places import SPOTS
from world.regions import center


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
            p['pos'] = self.f.wild[self.ident]['pos'].copy()  # in reach of it

    def wild_win(self, i=0):
        f = self.f
        foe = dict(f.wild[self.ident])
        f.players[i]['pos'] = f.wild[self.ident]['pos'].copy()
        f.act(i, 'challenge', self.ident)
        self.assertTrue(f.fights[i])
        f.finish(i, 'victory')
        return foe, f.results[i]

    def test_a_lost_story_battle_says_where_to_go_on(self):
        f = self.f
        site = SPOTS['bay_west']
        for level, count, words in ((4, 1, '再抓 2 只'), (4, 3, '到 9 级'), (30, 3, '换几只')):
            for i in (0, 1):
                party(f, i, [member(k, level, 0) for k in ('squirtle', 'mareep', 'geodude')[:count]])
                f.players[i].update(region=site['z'], pos=center(site['x'], site['y']))
            f.begin_trial(0, 'bay_west', False)
            f.finish(0, 'B')
            self.assertIn(words, str(f.results[0]['advice']))
            f.results[0] = None
        f.begin_trial(0, 'bay_west', False)
        f.finish(0, 'A')
        self.assertNotIn('advice', f.results[0])

    def test_wild_rows_bench_cap_and_evolution(self):
        f = self.f
        # Number 0 needs one more point to evolve at Lv.5, number 1 is in the team but did not
        # fight, and number 2 is at the cap of Lv.10 without badges.
        lead = member('charmander', 4, 9)
        lead['xp'] = curve('charmander')[4] - 1
        party(f, 0, [lead, member('squirtle', 3, 9), member('bulbasaur', 10, 9, cap=10)])
        bench_before = f.books[0][1]
        foe, res = self.wild_win()
        rows = res['growth']
        self.assertEqual([r['slot'] for r in rows], [0, 1, 2])
        top, bench, full = rows
        # The lead fought, reached Lv.5 and evolved.
        self.assertTrue(top['lead'] and top['fought'])
        self.assertEqual((top['old'], top['form'], top['prior'], top['level']),
                         ('charmander', 'charmeleon', 4, 5))
        self.assertTrue(top['levelled'] and top['evolved'])
        self.assertEqual(f.books[0][0]['form'], 'charmeleon')
        self.assertEqual(f.players[0]['lead'], 'charmeleon')
        # Did not fight: gets exactly reward(share=BENCH_SHARE), less than the full amount.
        self.assertFalse(bench['fought'])
        expect = reward(bench_before, foe, LINES['squirtle'], 10, BENCH_SHARE)
        self.assertEqual(f.books[0][1], expect)
        self.assertEqual(bench['gained'], expect['xp'] - bench_before['xp'])
        base = SPECIES.get(foe['key'], (None, 50 + 5 * foe['rank']))[1]
        self.assertGreater(bench['gained'], 0)
        self.assertLessEqual(bench['gained'], scaled_xp(base, foe['level'], 3))
        # At the cap: no experience, marked capped, with a hint about badges.
        self.assertEqual(full['gained'], 0)
        self.assertTrue(full['capped'])
        self.assertFalse(full['levelled'])
        self.assertIn('徽章', res['capHint'])
        self.assertEqual(res['cap'], 10)
        # Data of the bar: experience before and after, start of the level, and what the next one
        # needs.
        self.assertEqual(top['bar'][0], lead['xp'])
        self.assertEqual(top['bar'][3], f.books[0][0]['xp'])
        self.assertEqual(top['bar'][4], curve('charmander')[4])
        self.assertIsNone(full['bar'][5])
        self.assertEqual(res['rule'], share_rule())
        self.assertIn('跟队经验', res['rule'])
        # Older fields stay as they were.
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
        # Looking again after a reconnect or redraw gives the same result; ending the battle twice
        # pays nothing more.
        self.assertEqual(f.view(0), first)
        self.assertEqual(first['id'], res['id'])
        f.finish(0, 'victory')
        self.assertEqual(f.books[0], books)
        self.assertIs(f.results[0], res)
        f.act(0, 'ok', None)
        self.assertIsNone(f.results[0])
        self.assertEqual(f.books[0], books)
        # The next battle has a new number.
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
        self.assertEqual([(r['key'], r['fought']) for r in a['growth']],
                         [('charmander', True), ('squirtle', False)])
        self.assertEqual([(r['key'], r['fought']) for r in b['growth']],
                         [('pichu', True), ('eevee', True), ('mareep', False)])
        for i, res in enumerate(f.results):
            for r in res['growth']:
                self.assertEqual(f.books[i][r['slot']]['xp'] - r['bar'][0], r['gained'])
                self.assertGreater(r['gained'], 0)
        # Closing the result on one side does not affect the other.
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
