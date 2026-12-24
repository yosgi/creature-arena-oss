"""Releasing partners: protected ones, releasing many at once, the experience formula and its cap,
evolving afterwards, replay protection, released partners that show up nowhere, old and new
saves, and two players who do not affect each other.
"""
import json
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from battle.encounter import curve, member, reward
from battle.formation import suggest
from battle.trials import Trial, active_slots
from creatures.field_data import LINES
from creatures.growth import BENCH_SHARE, SPECIES, scaled_xp
from field import release
from field.wild import Field
from world.places import SPOTS
from world.regions import HOME, Z, center

from test_saves import read, restored, room, write


def field(extra=0, seat=0, level=3):
    f = Field([dict(partner=0), dict(partner=1)], False, seed=1)
    for n in range(1, extra+1):
        f.add_mon(seat, member('pichu', level, Z('windmill_meadow')))
    return f


def released(f, i=0):
    return [n for n, m in enumerate(f.books[i]) if m.get('released')]


class Protection(unittest.TestCase):
    def test_starter_cannot_be_released(self):
        f = field(3)
        f.act(0, 'team', ['box', 0])
        f.act(0, 'team', ['release', [0]])
        self.assertEqual([], released(f))
        self.assertIn('初始伙伴', f.notices[0][1])
        # Hidden in a batch it is refused as well: the whole request does nothing.
        f.act(0, 'team', ['release', [3, 0]])
        self.assertEqual([], released(f))

    def test_last_party_member_stays(self):
        f = field(2)
        for n in (0, 1):
            f.act(0, 'team', ['box', n])
        self.assertEqual([2], f.party[0])
        f.act(0, 'team', ['release', [2]])
        self.assertEqual([], released(f))
        self.assertIn('至少要留一只', f.notices[0][1])
        # A team member can be released while others are in the team.
        f.act(0, 'team', ['in', 1])
        f.act(0, 'team', ['release', [2]])
        self.assertEqual([2], released(f))
        self.assertEqual([1], f.party[0])
        self.assertEqual(1, f.players[0]['slot'])

    def test_not_while_fighting(self):
        f = field(3)
        ident = max(f.wild) - 1
        f.wild[ident]['pos'] = [HOME[0], HOME[1]+48]  # next to the trainers: nothing wild lives on the square
        f.players[0]['pos'] = HOME.copy()
        f.act(0, 'challenge', ident)
        self.assertTrue(f.fights[0])
        # During a battle act goes to the battle, and calling manage directly is refused too.
        f.manage(0, ['release', [3]])
        self.assertEqual([], released(f))
        self.assertIn('对战中', f.notices[0][1])

    def test_legends_and_bonded_bosses_are_protected(self):
        f = field(1)
        # Legends and bosses that joined carry `bond`, written when they come along and added to
        # old saves on loading.
        f.add_mon(0, dict(member('raikou', 10, Z('windmill_meadow')), bond='raikou'))
        f.add_mon(0, dict(member('magikarp', 7, Z('shipwreck_bay')), form='gyarados', bond='bay'))
        # Without bond it was caught in the wild and can be released, even if it has the form of a
        # boss.
        f.add_mon(0, dict(member('gastly', 6, Z('mist_pines')), form='gengar'))
        f.seen[0]['caught:school'] = True
        for n in (2, 3):
            f.act(0, 'team', ['release', [n]])
            self.assertNotIn(n, released(f), n)
        self.assertEqual('legend', f.bonded(0, 2))
        self.assertEqual('bond', f.bonded(0, 3))
        self.assertEqual('', f.bonded(0, 4))
        self.assertEqual({'0', '2', '3'}, set(f.trip_view(0)['locked']))
        f.act(0, 'team', ['release', [4]])
        self.assertEqual([4], released(f))

    def test_wild_catch_after_a_boss_can_be_released(self):
        f = field(1)
        # Joined by the Koffing swarm (with bond), and later caught a wild Koffing and a Weezing.
        f.add_mon(0, dict(member('koffing', 17, Z('fog_woods')), bond='fog_swarm'))
        f.seen[0]['caught:fog_swarm'] = True
        f.add_mon(0, member('koffing', 15, Z('fog_woods')))
        f.add_mon(0, dict(member('koffing', 18, Z('fog_woods')), form='weezing'))
        # Loading does not mark the wild ones as bonded.
        f.clean_party()
        self.assertEqual(['fog_swarm', None, None], [f.books[0][n].get('bond') for n in (2, 3, 4)])
        f.act(0, 'team', ['release', [2]])
        self.assertEqual([], released(f))
        f.act(0, 'team', ['release', [3, 4]])
        self.assertEqual([3, 4], released(f))

    def test_old_save_bonds_are_stamped_once_per_spot(self):
        f = field(1)
        # An old save without bond: the bosses of shipwreck bay and the old school joined, and a
        # Magikarp and a Gyarados were caught in the wild.
        # 2 a wild Magikarp (its form comes before the boss)
        f.add_mon(0, member('magikarp', 5, Z('starfall_lake')))
        # 3 the earliest Gyarados = the bonded one
        f.add_mon(0, dict(member('magikarp', 7, Z('shipwreck_bay')), form='gyarados'))
        # 4 caught in the wild later
        f.add_mon(0, dict(member('magikarp', 9, Z('starfall_lake')), form='gyarados'))
        # 5 the bonded Gengar
        f.add_mon(0, dict(member('gastly', 6, Z('mist_pines')), form='gengar'))
        for m in f.books[0]:
            m.pop('bond', None)
        f.seen[0].update({'caught:bay': True, 'caught:school': True})
        f.clean_party()
        self.assertEqual([None, None, 'bay', None, 'school'], [f.books[0][n].get('bond') for n in range(1, 6)])
        # Loading again marks no further ones.
        f.clean_party()
        self.assertEqual(['bay', 'school'], [m['bond'] for m in f.books[0] if m.get('bond')])
        f.act(0, 'team', ['release', [3]])
        f.act(0, 'team', ['release', [5]])
        self.assertEqual([], released(f))
        f.act(0, 'team', ['release', [2, 4]])
        self.assertEqual([2, 4], released(f))

    def test_old_save_bond_skips_an_earlier_wild_catch(self):
        """A Koffing was caught in the misty woods before the swarm joined: in an old save bond
        goes to the boss (level 17), not to the one caught first.
        """
        f = field(1)
        f.add_mon(0, member('koffing', 15, Z('fog_woods')))  # 2 caught in the wild before
        f.add_mon(0, member('koffing', 17, Z('fog_woods')))  # 3 the bonded boss
        for m in f.books[0]:
            m.pop('bond', None)
        f.seen[0]['caught:fog_swarm'] = True
        f.clean_party()
        self.assertEqual([None, 'fog_swarm'], [f.books[0][n].get('bond') for n in (2, 3)])
        f.act(0, 'team', ['release', [3]])
        self.assertEqual([], released(f))
        f.act(0, 'team', ['release', [2]])
        self.assertEqual([2], released(f))

    def test_old_save_bond_prefers_form_then_area_then_level(self):
        f = field(1)
        # 2 another form (evolved)
        f.add_mon(0, dict(member('koffing', 17, Z('fog_woods')), form='weezing'))
        f.add_mon(0, member('koffing', 17, Z('mist_pines')))  # 3 another zone
        f.add_mon(0, member('koffing', 12, Z('fog_woods')))  # 4 right zone, 5 levels apart
        f.add_mon(0, member('koffing', 16, Z('fog_woods')))  # 5 right zone, 1 level apart
        for m in f.books[0]:
            m.pop('bond', None)
        f.seen[0]['caught:fog_swarm'] = True
        f.stamp_bonds(0)
        self.assertEqual([5], [n for n, m in enumerate(f.books[0]) if m.get('bond') == 'fog_swarm'])
        # The evolved one is only chosen when no form matches.
        for n in (3, 4, 5):
            f.books[0][n]['released'] = True
        f.books[0][5].pop('bond')
        f.stamp_bonds(0)
        self.assertEqual('fog_swarm', f.books[0][2].get('bond'))

    def test_bad_bond_values_are_dropped(self):
        f = field(3)
        f.books[0][1]['bond'] = ['bay']
        f.books[0][2]['bond'] = 'nowhere'
        f.books[0][3]['bond'] = 'bay'
        f.clean_party()
        self.assertNotIn('bond', f.books[0][1])
        self.assertNotIn('bond', f.books[0][2])
        self.assertEqual('bay', f.books[0][3]['bond'])
        view = f.trip_view(0)
        self.assertEqual({'0', '3'}, set(view['locked']))
        # Without loading, a bad value does not break sending either.
        f.books[0][1]['bond'] = {'x': 1}
        self.assertEqual({'0', '3'}, set(f.trip_view(0)['locked']))

    def test_befriend_marks_the_bond(self):
        f = field()
        key = 'raikou'
        s = SPOTS[key]
        f.seen[0][key] = '胜利'
        # Raikou only appears in a thunderstorm. This test is about whether "come along" writes
        # bond, so it is simply put nearby.
        f.nearest = lambda i, k: dict(SPOTS[k])
        f.players[0]['pos'] = list(center(s['x'], s['y']))
        # fills a place, so that the team has more than one
        f.add_mon(0, dict(member('pichu', 3, 9)))
        before = len(f.books[0])
        f.panel[0] = (key, 1)
        f.ticket = 1
        f.resolve(0, [1, 'befriend'])
        self.assertEqual(before+1, len(f.books[0]))
        self.assertEqual(key, f.books[0][-1]['bond'])
        self.assertEqual(release.LOCKED['legend'], f.lock_reason(0, len(f.books[0])-1))

    def test_malformed_ops_do_nothing(self):
        f = field(4)
        before = [dict(m) for m in f.books[0]]
        for v in (['release'], ['release', 3], ['release', []], ['release', [3, 3]], ['release', [99]],
                  ['release', [-1]], ['release', ['3']], ['release', [True]], ['release', [3.0]],
                  ['release', [3], [0]], ['release', [3], f.party[0], 'x'], ['release', None],
                  ['release', list(range(1, release.MAX_IDS+2))]):
            f.act(0, 'team', v)
            self.assertEqual(before, f.books[0], v)
            self.assertIsNone(f.results[0], v)


class Batch(unittest.TestCase):
    def test_release_several_boxed_at_once(self):
        f = field(9)
        self.assertEqual([0, 1, 2, 3, 4, 5], f.party[0])
        coins = f.life.coins[0]
        stage = f.changes[0]
        f.act(0, 'team', ['release', [6, 7, 9], f.party[0].copy()])
        # the scene is not rebuilt, so an open panel stays open
        self.assertEqual(stage, f.changes[0])
        self.assertEqual([6, 7, 9], released(f))
        self.assertEqual(10, len(f.books[0]))  # the book does not get shorter, and numbers stay
        self.assertEqual([0, 1, 2, 3, 4, 5], f.party[0])
        self.assertEqual(coins+3*release.COINS, f.life.coins[0])
        # Shown in place instead of on the result screen: the box stays open for the next batch.
        self.assertIsNone(f.results[0])
        self.assertEqual('field', f.view(0)['kind'])
        res = f.trip_view(0)['released']
        self.assertEqual([6, 7, 9], res['ids'])
        self.assertEqual([0, 1, 2, 3, 4, 5], [r['slot'] for r in res['growth']])
        self.assertTrue(all(r['gained'] > 0 for r in res['growth']))
        self.assertTrue(res['id'])
        self.assertEqual(3, f.stats[0]['released'])
        self.assertEqual(3, sum('回到了 风车草原的原野' in line for line in f.log[0]))
        f.act(0, 'team', ['release', [8], f.party[0].copy()])
        self.assertEqual([6, 7, 8, 9], released(f))
        self.assertNotEqual(res['id'], f.releases[0]['id'])

    def test_a_big_batch_is_one_line_in_the_journal(self):
        f = field(40)
        lines = len(f.log[0])
        f.act(0, 'team', ['release', list(range(6, 6+release.MAX_IDS)), f.party[0].copy()])
        self.assertEqual(release.MAX_IDS, len(released(f)))
        self.assertEqual(['%d 只伙伴回到了原野。' % release.MAX_IDS], [x for x in f.log[0][lines:] if '回到了' in x])

    def test_releasing_the_follower_moves_the_lead(self):
        f = field(3)
        f.act(0, 'team', ['lead', 2])
        self.assertEqual(2, f.players[0]['slot'])
        f.act(0, 'team', ['release', [2]])
        self.assertEqual([0, 1, 3], f.party[0])
        self.assertEqual(0, f.players[0]['slot'])
        self.assertEqual(f.books[0][0]['form'], f.players[0]['lead'])
        self.assertEqual([0, 1, 3], active_slots(f, 0))


class Formula(unittest.TestCase):
    def test_one_release_is_worth_less_than_the_bench_share_of_beating_it(self):
        f = field(2)
        f.act(0, 'team', ['box', 2])
        lead = f.books[0][0]
        target = f.books[0][2]
        beat = reward(lead, dict(key=target['key'], level=target['level'], rank=0), LINES[lead['key']])['xp']-lead['xp']
        f.act(0, 'team', ['release', [2]])
        got = f.releases[0]['growth'][0]['gained']
        cap = f.level_cap(0)
        expected = int(scaled_xp(SPECIES['pichu'][1], target['level'], cap)*release.SHARE)
        self.assertEqual(expected, got)
        self.assertLess(got, beat*BENCH_SHARE)
        # The reference level is the cap: every team member gets the same points, whatever their
        # own level.
        self.assertEqual({got}, {r['gained'] for r in f.releases[0]['growth'] if not r['capped']})
        self.assertEqual(0, f.releases[0]['coins'])

    def test_batches_and_streaks_have_diminishing_returns(self):
        one = field(13)
        one.act(0, 'team', ['release', [7]])
        single = one.releases[0]['growth'][0]['gained']
        many = field(13)
        many.act(0, 'team', ['release', list(range(7, 14))])
        batch = many.releases[0]['growth'][0]['gained']
        self.assertGreater(batch, single)
        self.assertLess(batch, 7*single*.75)
        # One more right afterwards: the fatigue is still there, so it gives less than the first
        # time.
        many.act(0, 'ok', None)
        many.add_mon(0, member('pichu', 3, 9))
        many.act(0, 'team', ['release', [14]])
        later = many.releases[0]['growth'][0]['gained']
        self.assertLess(later, single)
        self.assertGreaterEqual(later, max(1, int(single*release.FLOOR)-1))
        # After enough rest the fatigue is gone, and it gives as much as the first time.
        many.act(0, 'ok', None)
        many.now += release.RECOVER*20
        many.add_mon(0, member('pichu', 3, 9))
        many.act(0, 'team', ['release', [15]])
        self.assertEqual(single, many.releases[0]['growth'][0]['gained'])

    def test_bulk_is_never_worse_than_singles_at_the_same_moment(self):
        """Releasing 12 at once gives no less than 12 single releases at the same moment (a batch
        takes the fatigue from large to small experience).
        """
        def build():
            f = field(5, level=2)
            for n in range(12):
                f.add_mon(0, member('pichu' if n % 2 else 'magikarp', 10+n, Z('windmill_meadow')))
            return f
        ids = list(range(6, 18))
        bulk = build()
        bulk.act(0, 'team', ['release', ids, bulk.party[0].copy()])
        singles = build()
        for n in ids:
            singles.act(0, 'team', ['release', [n], singles.party[0].copy()])
            singles.act(0, 'ok', None)
        self.assertEqual(released(bulk), released(singles))
        for n in bulk.party[0]:
            a, b = bulk.books[0][n], singles.books[0][n]
            self.assertGreaterEqual(a['xp'], b['xp'], n)
            self.assertGreaterEqual(a['level'], b['level'], n)
        self.assertEqual(bulk.release_fatigue, singles.release_fatigue)
        # Single releases from large to small give the same as a batch.
        best = build()
        for n in sorted(ids, key=lambda n: -release.worth(best.books[0][n], best.level_cap(0))):
            best.act(0, 'team', ['release', [n], best.party[0].copy()])
            best.act(0, 'ok', None)
        for n in bulk.party[0]:
            self.assertEqual(bulk.books[0][n]['xp'], best.books[0][n]['xp'], n)
        # And it really gained more than one level. One request used to give one level at most,
        # which made batches worse.
        self.assertGreaterEqual(bulk.books[0][1]['level'], 5)

    def test_bulk_xp_ignores_id_order(self):
        """The same numbers give the same experience in whatever order the client sends them."""
        import itertools
        def build():
            f = field(5, level=2)
            for n, (key, lv) in enumerate([('magikarp', 9), ('pichu', 14), ('magikarp', 20), ('pichu', 6)]):
                f.add_mon(0, member(key, lv, Z('windmill_meadow')))
            return f
        seen = set()
        for order in itertools.permutations(range(6, 10)):
            f = build()
            f.act(0, 'team', ['quote', list(order), f.party[0].copy(), 1])
            quoted = tuple(r['gained'] for r in f.quotes[0]['growth'])
            self.assertEqual(list(order), f.quotes[0]['ids'])
            f.act(0, 'team', ['release', list(order), f.party[0].copy()])
            got = tuple(r['gained'] for r in f.releases[0]['growth'])
            self.assertEqual(quoted, got)
            seen.add(got)
        self.assertEqual(1, len(seen))

    def test_multipliers(self):
        self.assertEqual([1, .75, .5625], release.multipliers(0, 3))
        self.assertEqual([release.FLOOR]*2, release.multipliers(100, 2))

    def test_level_cap_is_the_only_limit(self):
        f = field(13, level=20)
        lead = member('charmander', 10, 9, cap=10)
        f.books[0][0] = lead
        f.books[0][1] = dict(member('squirtle', 8, 9), xp=curve('squirtle')[8]-1)
        f.act(0, 'team', ['release', list(range(7, 14))])
        rows = {r['slot']: r for r in f.releases[0]['growth']}
        # With 0 badges the cap is Lv.10: a partner at the cap gains nothing.
        self.assertEqual(0, rows[0]['gained'])
        self.assertTrue(rows[0]['capped'])
        self.assertIn('Lv.10', f.releases[0]['capHint'])
        # There is no "one level at a time": 8 to 10 is two levels up to the cap, and the
        # experience beyond it is lost.
        self.assertEqual(10, rows[1]['level'])
        self.assertEqual(curve('squirtle')[9], f.books[0][1]['xp'])

    def test_evolution_after_release(self):
        f = field(7)
        lead = member('charmander', 4, 9)
        lead['xp'] = curve('charmander')[4]-1
        f.books[0][0] = lead
        f.act(0, 'team', ['release', [7]])
        row = f.releases[0]['growth'][0]
        self.assertTrue(row['evolved'])
        self.assertEqual('charmeleon', f.books[0][0]['form'])
        self.assertEqual('charmeleon', f.players[0]['lead'])
        self.assertIn('进化成了', f.seen[0]['evolution'])

    def test_quote_matches_the_release_and_changes_nothing(self):
        f = field(9)
        books = [dict(m) for m in f.books[0]]
        coins = f.life.coins[0]
        f.act(0, 'team', ['quote', [6, 8]])
        q = f.trip_view(0)['quote']
        self.assertEqual([6, 8], q['ids'])
        self.assertEqual(books, f.books[0])
        self.assertEqual(coins, f.life.coins[0])
        self.assertEqual(0, f.fatigue(0))
        f.act(0, 'team', ['release', [6, 8], f.party[0].copy()])
        self.assertEqual([r['gained'] for r in q['growth']], [r['gained'] for r in f.releases[0]['growth']])
        self.assertEqual(q['coins'], f.releases[0]['coins'])
        self.assertIsNone(f.quotes[0])
        # A quote for something that cannot be released gives the reason.
        f.act(0, 'ok', None)
        f.act(0, 'team', ['quote', [0]])
        self.assertIn('初始伙伴', f.quotes[0]['error'])


class Replay(unittest.TestCase):
    def test_same_op_twice_only_counts_once(self):
        f = field(9)
        op = ['release', [7, 8], f.party[0].copy()]
        f.act(0, 'team', op)
        f.act(0, 'ok', None)
        books = [dict(m) for m in f.books[0]]
        coins = f.life.coins[0]
        f.act(0, 'team', op)
        self.assertEqual(books, f.books[0])
        self.assertEqual(coins, f.life.coins[0])
        self.assertIsNone(f.results[0])
        # Half of them already released and half not: the whole request does nothing.
        f.act(0, 'team', ['release', [7, 9]])
        self.assertEqual([7, 8], released(f))

    def test_stale_party_is_dropped(self):
        f = field(9)
        seen = f.party[0].copy()
        f.act(0, 'team', ['swap', 1, 2])
        f.act(0, 'team', ['release', [7], seen])
        self.assertEqual([], released(f))

    def test_while_a_battle_result_is_open_nothing_happens(self):
        f = field(9)
        f.results[0] = dict(kind='wildResult', result='victory')
        f.act(0, 'team', ['release', [7]])
        self.assertEqual([], released(f))


class Excluded(unittest.TestCase):
    def setUp(self):
        self.f = f = field(9)
        f.act(0, 'team', ['release', [2, 7]])
        f.act(0, 'ok', None)

    def test_party_ops_ignore_released(self):
        f = self.f
        team = f.party[0].copy()
        self.assertNotIn(2, team)
        for v in (['in', 7], ['lead', 7], ['replace', 7, 1], ['swap', 7, 1], ['box', 7], ['up', 2]):
            f.act(0, 'team', v)
            self.assertEqual(team, f.party[0], v)
        f.act(0, 'lead', 7)
        self.assertNotIn(7, f.party[0])
        self.assertNotEqual(7, f.players[0]['slot'])

    def test_auto_team_and_suggestions_skip_released(self):
        f = self.f
        f.books[0][7] = dict(f.books[0][7], level=30)
        f.act(0, 'team', ['auto'])
        self.assertNotIn(7, f.party[0])
        self.assertNotIn(2, f.party[0])
        self.assertEqual(6, len(f.party[0]))
        for key in ('bay', 'gym' if 'gym' in SPOTS else 'school'):
            self.assertFalse({2, 7} & set(f.suggested(0, key)))
        self.assertEqual([0, 1, 3, 4, 5, 6, 8, 9], f.kept(0))
        self.assertEqual([1], suggest([member('pichu', 3, 9)]*2, ['gyarados'], pool=[1]))

    def test_battle_slots_skip_released(self):
        f = self.f
        f.party[0][:] = [0, 2, 7, 1]  # broken data
        f.clean_party()
        self.assertEqual([0, 1], f.party[0])
        spot = dict(SPOTS['bay'])
        trial = Trial(f, 0, spot, False)
        self.assertFalse({2, 7} & set(trial.slots[0]))
        trial.game.close()
        # A shared challenge (2v1, wild-picker): the released ones are in neither team.
        coop = Trial(f, 0, spot, True)
        self.assertTrue(coop.coop)
        self.assertFalse({2, 7} & set(coop.slots[0]))
        self.assertFalse(any(f.books[1][n].get('released') for n in coop.slots[1]))
        self.assertEqual(1, len(coop.game.spec['parties'][2]))
        coop.game.close()

    def test_counts_for_the_box_exclude_released_but_species_stay_known(self):
        f = self.f
        box = [n for n in f.kept(0) if n not in f.party[0]]
        self.assertNotIn(7, box)
        # "Caught before" still follows the whole book: the species progress of signposts and the
        # check for new species both know Pichu.
        owned = {b.get('key') for b in f.books[0]}
        self.assertIn('pichu', owned)


class Saves(unittest.TestCase):
    def test_released_entries_and_fatigue_persist(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            for n in range(4):
                f.add_mon(0, member('pichu', 3, Z('windmill_meadow')))
            f.act(0, 'team', ['release', [2, 3]])
            f.act(0, 'ok', None)
            fatigue = f.release_fatigue[0]
            r.save()
            back = restored(r.path).game.field
            self.assertEqual([2, 3], released(back))
            self.assertEqual(fatigue, back.release_fatigue[0])
            self.assertNotIn(2, back.party[0])
            self.assertEqual(f.books, back.books)

    def test_old_save_without_release_fields(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            for n in range(3):
                f.add_mon(0, member('pichu', 3, Z('windmill_meadow')))
            r.save()
            v = read(r.path)
            del v['data']['release_fatigue']
            for book in v['data']['books']:
                for m in book:
                    m.pop('released', None)
            write(r.path, v)
            back = restored(r.path).game.field
            self.assertEqual([[0, 0], [0, 0]], back.release_fatigue)
            self.assertEqual([], released(back))
            back.act(0, 'team', ['release', [3]])
            self.assertEqual([3], released(back))

    def test_bad_release_data_is_repaired(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            for n in range(3):
                f.add_mon(0, member('pichu', 3, Z('windmill_meadow')))
            r.save()
            v = read(r.path)
            v['data']['release_fatigue'] = ['x', [-1, 2]]
            v['data']['books'][0][0]['released'] = True  # a first partner can never be released
            v['data']['books'][0][1]['released'] = 'yes'  # only True counts
            v['data']['books'][0][2]['released'] = True
            v['data']['party'][0] = [2, 1]
            write(r.path, v)
            back = restored(r.path).game.field
            self.assertEqual([[0, 0], [0, 0]], back.release_fatigue)
            self.assertEqual([2], released(back))
            self.assertEqual([1], back.party[0])
            self.assertEqual(1, back.players[0]['slot'])


class LoadRepair(unittest.TestCase):
    def test_fatigue_is_clamped_on_load(self):
        """Values that are not finite, times in the future and huge fatigue are repaired on
        loading.
        """
        f = field(3)
        f.now = 500
        for raw, want in (([[float('nan'), 1], [3, float('inf')]], [[0, 0], [0, 0]]),
                          ([[2, 900], [10**9, 100]], [[2, 500], [release.MAX_FATIGUE, 100]]),
                          ([[True, 1], 'x'], [[0, 0], [0, 0]]),
                          ([[1.5, 400]], [[1.5, 400], [0, 0]])):
            f.release_fatigue = raw
            f.clean_party()
            self.assertEqual(want, f.release_fatigue, raw)
        # With the time cut to now it recovers as usual.
        f.release_fatigue = [[2, 10**6], [0, 0]]
        f.clean_party()
        f.now += release.RECOVER*2
        self.assertEqual(0, f.fatigue(0))

    def test_old_save_keeps_bonded_creatures_protected(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            f.add_mon(0, member('pichu', 3, Z('windmill_meadow')))
            f.add_mon(0, dict(member('magikarp', 7, Z('shipwreck_bay')), form='gyarados', bond='bay'))
            f.add_mon(0, dict(member('magikarp', 9, Z('starfall_lake')), form='gyarados'))
            f.seen[0]['caught:bay'] = True
            r.save()
            v = read(r.path)
            for book in v['data']['books']:
                for m in book:
                    m.pop('bond', None)
            write(r.path, v)
            back = restored(r.path).game.field
            self.assertEqual('bay', back.books[0][2].get('bond'))
            self.assertNotIn('bond', back.books[0][3])
            back.act(0, 'team', ['release', [2]])
            self.assertEqual([], released(back))
            back.act(0, 'team', ['release', [3]])
            self.assertEqual([3], released(back))


class QuoteNonce(unittest.TestCase):
    def test_quote_echoes_the_nonce(self):
        f = field(9)
        f.act(0, 'team', ['quote', [7], f.party[0].copy(), 41])
        q = f.quotes[0]
        self.assertEqual(41, q['nonce'])
        self.assertTrue(q['growth'])
        f.act(0, 'team', ['quote', [7], f.party[0].copy(), 42])
        self.assertEqual(42, f.quotes[0]['nonce'])

    def test_invalid_quotes_come_back_as_errors(self):
        f = field(9)
        stale = f.party[0].copy()
        f.act(0, 'team', ['swap', 1, 2])
        f.act(0, 'team', ['quote', [7], stale, 5])
        self.assertEqual(dict(ids=[7], nonce=5, error='队伍刚刚变了，请重新选择。'), f.quotes[0])
        for n, v in enumerate((['quote', [99], f.party[0].copy(), 6], ['quote', [7, 7], f.party[0].copy(), 7],
                               ['quote', 'x', f.party[0].copy(), 8], ['quote', list(range(1, release.MAX_IDS+3)), f.party[0].copy(), 9],
                               ['quote', [0], f.party[0].copy(), 10])):
            f.act(0, 'team', v)
            self.assertEqual(v[3], f.quotes[0]['nonce'], v)
            self.assertTrue(f.quotes[0]['error'], v)
            self.assertNotIn('growth', f.quotes[0])
        # Numbers that failed the check (NaN, huge integers, strings, out of range) are not sent
        # back, and the view can be written as strict JSON.
        for n, ids in enumerate(([float('nan')], [float('inf')], [2 ** 80], ['7'], [99], [7, None], list(range(1, release.MAX_IDS+3)))):
            f.act(0, 'team', ['quote', ids, f.party[0].copy(), 20 + n])
            self.assertEqual(dict(ids=None, nonce=20 + n), {k: f.quotes[0][k] for k in ('ids', 'nonce')}, ids)
            json.dumps(f.view(0), allow_nan=False)
        # Checked numbers are sent back, so the dialog can match the quote.
        f.act(0, 'team', ['quote', [7, 7], f.party[0].copy(), 30])
        self.assertEqual([7, 7], f.quotes[0]['ids'])
        # With a bad nonce the whole request is dropped.
        before = f.quotes[0]
        for bad in ('1', -1, 2**31, 1.5, True):
            f.act(0, 'team', ['quote', [7], f.party[0].copy(), bad])
            self.assertIs(before, f.quotes[0])
        # release takes no fourth item.
        f.act(0, 'team', ['release', [7], f.party[0].copy(), 3])
        self.assertEqual([], released(f))


class Coop(unittest.TestCase):
    def test_each_seat_owns_its_book(self):
        f = field(4, seat=0)
        for n in range(4):
            f.add_mon(1, member('pichu', 3, 9))
        other = [dict(m) for m in f.books[1]]
        coins = f.life.coins[1]
        f.act(0, 'team', ['release', [3, 4]])
        self.assertEqual(other, f.books[1])
        self.assertEqual(coins, f.life.coins[1])
        self.assertIsNone(f.results[1])
        self.assertEqual([0, 0], f.release_fatigue[1])
        f.act(1, 'team', ['release', [3]])
        self.assertEqual([3], released(f, 1))
        self.assertEqual([3, 4], released(f, 0))
        self.assertIsNone(f.trip_view(1)['quote'])


if __name__ == '__main__':
    unittest.main()


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class Client(unittest.TestCase):
    """Quote numbers of the dialog start at random on every load, and a quote is only used when
    its number and the partner numbers both match.
    """
    def run_node(self, body):
        web = Path(__file__).parents[1] / 'web' / 'field.js'
        script = "const f=await import(%s);%s" % (json.dumps(web.as_uri()), body)
        out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual('', out.stderr)
        return json.loads(out.stdout)

    def test_nonce_is_seeded_randomly(self):
        seeds = {self.run_node("console.log(JSON.stringify(f.askNonceNow()))") for _ in range(3)}
        self.assertGreater(len(seeds), 1)
        self.assertTrue(all(type(n) is int and 0 <= n < 2**31 for n in seeds))

    def test_quote_must_match_ids_and_nonce(self):
        r = self.run_node("""
          const ask={ids:[3,5],nonce:7}
          console.log(JSON.stringify([
            f.quoteMatches({ids:[3,5],nonce:7},ask), f.quoteMatches({ids:[3,6],nonce:7},ask),
            f.quoteMatches({ids:[3],nonce:7},ask), f.quoteMatches({ids:[3,5],nonce:8},ask),
            f.quoteMatches({ids:null,nonce:7,error:'x'},ask), f.quoteMatches(null,ask)]))""")
        self.assertEqual([True, False, False, False, False, False], r)

    def test_pick_duplicates_keeps_the_best_and_spares_the_precious(self):
        """"Select duplicates" keeps the strongest of each species, never selects those in the
        team, locked, shiny or of high level, and stays within the limit.
        """
        r = self.run_node("""
          const m=(form,level,o={})=>({form,level,xp:0,...o})
          const book=[m('a',5),m('a',9),m('a',3),m('b',4),m('b',8),m('b',2,{shiny:true}),m('c',7),m('d',20),m('d',16),m('d',6)]
          const box=[1,2,3,4,5,6,7,8,9], rules={max:12,confirmLevel:15}
          console.log(JSON.stringify([f.duplicates(book,box,[0],{},rules),f.duplicates(book,box,[0],{4:'x'},rules),
            f.duplicates(book,box,[0],{},{max:2,confirmLevel:15}),f.duplicates(book,[6],[0],{},rules)]))""")
        # a in the team is Lv.5 and the shiny b that stays is Lv.2: partners in the box with a
        # higher level are not selected, because releasing cannot be undone.
        self.assertEqual([[2, 9], [2, 3, 9], [2, 9], []], r)

    def test_page_turn_in_bulk_mode_focuses_a_partner_not_the_release_button(self):
        """Changing pages in batch release: the pad starts on the first one that can be selected,
        not on the golden "release selected".
        """
        pad = Path(__file__).parents[1] / 'web' / 'pad.js'
        script = "const p=await import(%s);" % json.dumps(pad.resolve().as_uri()) + """
            const el=(id,gold,row,mon)=>({id,textContent:id,classList:{contains:c=>c==='gold'&&gold},
              closest:()=>null,matches:s=>s==='.monRow'?!!(mon||row):s==='.monRow[aria-pressed]'&&!!row});
            const go=el('bulkGo',true), locked=el('locked',false,false,true), mon=el('mon',false,true);
            console.log(JSON.stringify([p.preferred([go,locked,mon]).id,p.preferred([go,locked]).id]))"""
        out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual(0, out.returncode, out.stderr)
        self.assertEqual(['mon', 'locked'], json.loads(out.stdout))
