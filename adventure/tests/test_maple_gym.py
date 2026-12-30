"""The twin gym of Maple Bridge: in solo play the AI takes the second seat, with two players both
play cards; badges and saves. Where the map has no room.maple_gym or maple_bridge, a patch puts
the gym into Tide town for the test.
"""
import gzip
import json
import tempfile
import unittest
from unittest.mock import patch

from battle.encounter import member
from battle.trials import TWINS, Trial, coop_budget
from creatures.field_data import FAMILY
from field.wild import Field
from stories.home_gyms import MAPLE_GYM, install_maple
from world.places import SPOTS
from world.regions import REGION_INDEX, center

from test_chapter1_world import cleared_gym_staff
from test_saves import restored, room

# Temporary places near the start in Tide town; a fixture, not the real layout.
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
        for i in (0, 1):
            cleared_gym_staff(f, 'maple', i)
        return f

    def panel(self, f, key, i=0):
        # Look at the last result first.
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
        self.assertEqual(('gym', 'emberstag', 12, '枫叶徽章'),
                         (s['kind'], s['form'], s['level'], s['badge']))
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
        self.assertIn('两个挑战席', a['text'])
        # Asking for a battle alone without the panel is turned into one together.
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
        # Two trainers against the twins: each twin sends one partner, and they fight over the
        # lunch box (bento in gym_rules.gd).
        self.assertEqual(2, len(spec['opponents']))
        self.assertEqual(4, len(spec['parties']))
        self.assertEqual('bento', spec['gym'])
        lead, partner = (spec['parties'][n][0] for n in (2, 3))
        self.assertEqual(('crimsonhart', 12), (lead['family'], lead['level']))
        self.assertEqual(FAMILY['mapleling'], partner['family'])
        self.assertAlmostEqual(coop_budget(MAPLE_GYM,
                                           MAPLE_GYM['power']) * TWINS['maple']['health'][0],
                               lead['health'])
        self.assertIs(False, spec['partner_cards'])
        self.assertEqual('grass', spec['terrain'])
        # The AI runs the second seat: loaded, mounted and with assist on.
        self.assertEqual([False, True], trial.game.assist)
        self.assertEqual([False, True], trial.game.meta['mounted'])
        # Cards of the second seat are not taken for the player's input.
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
        # The cards of both players reach the referee's inbox.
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
        # The AI companion took part as well, so the battle is recorded for her.
        self.assertEqual('胜利', f.seen[1]['maple'])
        self.assertEqual(1, f.stats[0]['coops'])
        # A rematch gives no second badge and no second page in the keepsake book.
        self.win_gym(f, solo=True)
        self.assertEqual(3, f.badge_count(0))
        self.assertEqual(1, sum(p['id'] == 'maple_badge' for p in f.keepsakes[0]))
        # In solo play the AI rival gets no keepsake page.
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
            cleared_gym_staff(f, 'maple')
            self.two_badges(f)
            self.win_gym(f, solo=False)
            # The keepsake page of the station bench from old saves stays as it was.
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
            # Broken data does not stop loading: only pages in the right format are kept.
            v['data']['keepsakes'] = [[{'id': 'x', 'title': 't', 'text': 'ok'}, 'junk', {'id': 3}],
                                      'junk', []]
            r.path.write_bytes(gzip.compress(json.dumps(v).encode()))
            back = restored(r.path).game.field
            self.assertEqual([[{'id': 'x', 'title': 't', 'text': 'ok'}], []], back.keepsakes)


class Students(unittest.TestCase):
    def test_each_may_wear_clothes_of_their_own(self):
        from field.wild import Field
        from world import places
        from world.regions import Z
        with patch.dict(places.GYM_STAFF):
            places.gym_staff('maple', 'room.maple_gym', 'grass',
                             [('一', 'hoppip', 8, '来'), ('二', 'hoppip', 8, '来')], ((1, 'tide_shelly'), 9))
            f = Field([dict(partner=0, name='小林'), dict(partner=1, name='小岚')], False, seed=1)
            f.players[0]['region'] = Z('room.maple_gym')
            self.assertEqual([(1, 'tide_shelly'), 9], [q['look'] for q in f.gym_staff(0)])


if __name__ == '__main__':
    unittest.main()
