"""钓鱼：假咬钩、咬钩窗口、拉线小游戏的服务端重放、收获表、钓上岸的伙伴（只能先对战再投球）。"""
import json
import math
import shutil
import subprocess
from pathlib import Path
import unittest
from random import Random
from unittest.mock import patch

from activities import fishing
from activities.fishing import Reel, outcome, schedule, tap_ok, KEYS
from activities.life import PIERS
from world.regions import center, cell
from field.wild import Field, HOOK_STAY



class ReelTest(unittest.TestCase):
    def test_sequence_and_difficulty(self):
        for tier, beats in [('loot', 3), ('common', 3), ('rare', 4), ('very-rare', 4)]:
            sim = Reel(Random(13), tier, False, 5)
            self.assertEqual(len(set(sim.keys)), beats)
            self.assertTrue(set(sim.keys) <= set(KEYS))
            self.assertGreater(Reel(Random(13), tier, True, 5).window, sim.window)
            for i, key in enumerate(sim.keys):
                self.assertEqual(sim.key, key)
                sim.advance(5 + i * .3, key)
            self.assertEqual(sim.result, 'win')

    def test_wrong_key_and_timeout(self):
        sim = Reel(Random(5), 'rare', False, 0)
        key = sim.key
        wrong = next(k for k in KEYS if k != key)
        sim.advance(.1, wrong)
        self.assertEqual((sim.done, sim.mistakes, sim.turn, sim.key), (0, 1, 1, key))
        sim.advance(.2, key)
        self.assertEqual(sim.done, 1)
        sim.advance(.3, key)
        self.assertEqual(sim.result, 'lose')
        sim = Reel(Random(5), 'common', False, 0)
        sim.advance(sim.deadline + fishing.TABLE['grace'] - .01)
        self.assertEqual(sim.mistakes, 0)
        for _ in range(2):
            sim.advance(sim.deadline + fishing.TABLE['grace'] + .01)
        self.assertEqual(sim.result, 'timeout')

    def test_schedule(self):
        rng = Random(1)
        for _ in range(500):
            nibbles, bite, window = schedule(rng, False)
            self.assertTrue(1 <= len(nibbles) <= 3)
            self.assertEqual(nibbles, sorted(nibbles))
            self.assertGreater(bite, nibbles[-1] + .8)
            self.assertEqual(window, fishing.TABLE['window'])
        self.assertEqual(schedule(rng, True)[2], fishing.TABLE['window_bait'])

    def test_outcome_table(self):
        for bait, rare_rate in ((False, .03), (True, .10)):
            rng = Random(11)
            draws = [outcome(rng, bait, False, False) for _ in range(20000)]
            tiers = [d[0] for d in draws]
            self.assertAlmostEqual(tiers.count('very-rare') / 20000, rare_rate, delta=.01)
            self.assertAlmostEqual(tiers.count('common') / 20000, .35, delta=.015)
            self.assertAlmostEqual(tiers.count('loot') / 20000, 1 - .35 - rare_rate, delta=.015)
            items = {d[1] for d in draws if d[0] == 'loot'}
            self.assertEqual(items, {'coins', 'bait', 'bread', 'balls'})
            self.assertEqual({d[1] for d in draws if d[0] == 'common'}, {'wooper', 'marill'})
            self.assertEqual({d[1] for d in draws if d[0] == 'very-rare'}, {'dratini'})
        rng = Random(2)
        self.assertEqual({outcome(rng, True, True, True)[1] for _ in range(3000)} - {'shellder', 'kabuto', 'coins', 'bait', 'bread', 'balls'},
                         {'lapras'})

    def test_approved_regional_pools_and_weights(self):
        regions = {
            'tide_town': (('shellder','krabby','squirtle'),('shellder','seel','kabuto')),
            'windmill_meadow': (('magikarp','slowpoke','mudkip'),('marill','slowpoke','mudkip')),
            'starfall_lake': (('psyduck','totodile','dratini'),('wooper','totodile','dratini')),
        }
        for region, days in regions.items():
            for night, species in enumerate(days):
                for bait in (False, True):
                    expected = [45,35,15,5] if bait else [60,30,8,2]
                    if region == 'starfall_lake' and night:
                        expected[0] -= 1
                        expected[-1] += 1
                    rng = Random(23)
                    catches = [outcome(rng,bait,region=='tide_town',bool(night),region) for _ in range(12000)]
                    for tier, rate in zip(fishing.TIERS,expected):
                        selection = [d for d in catches if d[0]==tier]
                        self.assertAlmostEqual(len(selection)/12000,rate/100,delta=.015)
                        if tier != 'loot':
                            self.assertEqual({d[1] for d in selection},{species[fishing.TIERS.index(tier)-1]})
        self.assertEqual(13,len({key for days in regions.values() for pool in days for key in pool}))

    def test_tap_ok(self):
        self.assertTrue(tap_ok([1, 0, 'a']))
        for bad in ([True, 0, 'a'], [1, 0.0, 'b'], [1, 0, 'z'], [1, 0, {}],
                    [1, 0, 'x', 0], [], None, 'win', {'key': 'y'}):
            self.assertFalse(tap_ok(bad), bad)


class FishingField(unittest.TestCase):
    def setUp(self):
        self.f = Field([dict(partner=0), dict(partner=1)], False, seed=42)
        self.life = self.f.life
        self.z = 9
        self.x, self.y = PIERS[self.z]
        for i, p in enumerate(self.f.players):
            p.update(region=self.z, pos=center(self.x + i * 3, self.y - 1))

    def cast(self, i=0, bait=False):
        self.life.bags[i]['bait'] = int(bait)
        self.life.cast(self.f, i, self.z, self.x + i * 3, self.y)
        return self.life.lines[i]

    def hook(self, i=0, catch=('loot', 'coins', 5), tier=None, bait=False):
        line = self.cast(i, bait)
        self.f.now = line['bite']
        self.f.act(i, 'reel', None)
        self.assertEqual(line['phase'], 'fight')
        line['catch'] = catch
        line['sim'] = Reel(Random(1), tier or catch[0], bait, self.f.now)
        return line, line['sim'].keys

    def play(self, i, line, inputs, step=.25):
        sim = line['sim']
        for key in inputs:
            if self.life.lines[i] is not line:
                break
            self.f.now += step
            self.f.act(i, 'fish', [line['id'], sim.turn, key])
        return sim.result

    def test_early_reel_preserves_line(self):
        line = self.cast()
        for t in (line['cast'] + .2, line['nibbles'][0] + .1):
            self.f.now = t
            self.f.act(0, 'reel', None)
            self.assertIs(self.life.lines[0], line)
            self.assertIn('等浮漂', self.f.notices[0][1])
        self.assertEqual(len(self.f.books[0]), 1)

    def test_bite_window_and_grace(self):
        for bait, window in ((False, fishing.TABLE['window']), (True, fishing.TABLE['window_bait'])):
            line = self.cast(bait=bait)
            self.assertEqual(line['window'], window)
            self.f.now = line['bite'] + window + fishing.TABLE['grace'] - .01
            self.f.act(0, 'reel', None)
            self.assertEqual(line['phase'], 'fight')
            self.f.act(0, 'reel', 'cut')
            line = self.cast(bait=bait)
            self.f.now = line['bite'] + window + fishing.TABLE['grace']
            self.f.act(0, 'reel', None)
            self.assertIsNone(self.life.lines[0])
        # 不提竿：窗口过了浮漂浮上来。
        line = self.cast()
        self.f.now = line['end']
        self.f.tick(.075)
        self.assertIsNone(self.life.lines[0])

    def test_view_sends_schedule_and_game(self):
        line = self.cast()
        self.f.now += .5
        v = self.f.view(0)['lines'][0]
        self.assertEqual(v['phase'], 'wait')
        self.assertAlmostEqual(v['t'], .5)
        self.assertAlmostEqual(v['bite'], line['bite'] - line['cast'], places=2)
        self.assertNotIn('game', v)
        self.f.now = line['bite']
        self.f.act(0, 'reel', None)
        v = self.f.view(0)['lines'][0]
        self.assertEqual(v['game']['key'], line['sim'].key)
        self.assertEqual(v['game']['turn'], 0)
        self.assertEqual(v['game']['done'], 0)
        self.assertNotIn('keys', v['game'])
        # 好友看得到浮漂在拉线，拿不到当前提示；收获由服务端保管。
        other = self.f.view(1)['lines'][0]
        self.assertEqual(other['phase'], 'fight')
        self.assertNotIn('game', other)
        self.assertNotIn('catch', str(self.f.view(0)['lines']))

    def test_win_loot_once(self):
        line, inputs = self.hook(catch=('loot', 'bait', 1))
        self.assertEqual(self.play(0, line, inputs), 'win')
        self.assertIsNone(self.life.lines[0])
        self.assertEqual(self.life.bags[0]['bait'], 1)
        haul = self.f.view(0)['haul']
        self.assertEqual(haul[2:5], ['loot', 'bait', 1])
        # 重发、再提竿都不会再给一次。
        for _ in range(3):
            self.f.act(0, 'fish', [line['id'], 0, 'a'])
            self.f.act(0, 'reel', None)
        self.assertEqual(self.life.bags[0]['bait'], 1)
        coins = self.life.coins[0]
        line, inputs = self.hook(catch=('loot', 'coins', 4))
        self.play(0, line, inputs)
        self.assertEqual(self.life.coins[0], coins + 4)
        # 背包满了折成金币。
        self.life.bags[0]['bread'] = 3
        line, inputs = self.hook(catch=('loot', 'bread', 1))
        self.play(0, line, inputs)
        self.assertEqual((self.life.bags[0]['bread'], self.life.coins[0]), (3, coins + 7))

    def test_lose_and_timeout_give_nothing(self):
        line, _ = self.hook(catch=('common', 'wooper', 2, 5), tier='rare')
        sim = line['sim']
        wrong = next(k for k in KEYS if k != sim.key)
        self.assertEqual(self.play(0, line, [wrong, wrong]), 'lose')
        line, _ = self.hook(catch=('common', 'wooper', 2, 5))
        for _ in range(2):
            self.f.now = line['sim'].deadline + fishing.TABLE['grace'] + .01
            self.f.tick(.075)
        self.assertIsNone(self.life.lines[0])
        self.assertEqual(line['sim'].result, 'timeout')
        self.assertFalse(self.f.hooked)
        self.assertEqual(len(self.f.books[0]), 1)

    def test_cheating_input_rejected(self):
        line, inputs = self.hook(catch=('rare', 'dratini', 2, 5))
        sim = line['sim']
        for bad in ([line['id'], 0, float('nan')], [line['id'], 0, True], [line['id'] + 1, 0, 'a'],
                    [line['id'], 99, 'a'], [line['id'], -1, 'a'], list(range(5000)), {'result': 'win'},
                    'win', None, [str(line['id']), 0, 'a']):
            self.f.act(0, 'fish', bad)
            self.f.act(0, 'reel', bad)
        self.assertEqual((sim.done, line['phase']), (0, 'fight'))
        self.f.act(0, 'fish', [line['id'], 0, sim.key])
        self.assertEqual(sim.done, 1)
        self.f.act(0, 'fish', [line['id'], 0, sim.key])
        self.assertEqual(sim.done, 1)
        # 拉线时走路、对战、交谈都不打断，也不生效。
        pos = list(self.f.players[0]['pos'])
        for action, value in (('axis', [1, 0]), ('move', [100, 100]), ('interact', 'pier'), ('challenge', max(self.f.wild))):
            self.f.act(0, action, value)
        self.assertIs(self.life.lines[0], line)
        self.assertIsNone(self.f.fights[0])
        self.f.tick(.3)
        self.assertEqual(self.f.players[0]['pos'], pos)

    def test_forced_battle_drops_the_line(self):
        # 剧情把人拉进对战（比如被扑）：钓线作废，结束后也不会补发收获。
        line, inputs = self.hook(catch=('loot', 'coins', 6))
        coins = self.life.coins[0]
        m = self.f.wild[max(self.f.wild)]
        self.f.start(0, m)
        self.f.tick(.075)
        self.assertIsNone(self.life.lines[0])
        self.f.finish(0, 'retreat')
        self.f.tick(15)
        self.assertEqual(self.life.coins[0], coins)

    def test_tick_never_raises_on_garbage(self):
        line, _ = self.hook()
        for bad in ([None] * 4, [line['id'], None, 1, 0], [line['id'], 0, 1, [1]], [{}] * 4, [line['id'], 0, 1, 1e308]):
            self.f.act(0, 'fish', bad)
        self.f.tick(.075)
        self.f.view(0)
        self.f.view(1)

    def land_creature(self, i=0, key='wooper', tier='common'):
        catch = (tier, key, 2, 5)
        line, inputs = self.hook(i, catch=catch)
        self.assertEqual(self.play(i, line, inputs), 'win')
        m = next(m for m in self.f.wild.values() if m.get('hooked') and m['owner'] == i)
        return m

    def test_hooked_creature_needs_battle(self):
        population = sum(map(len, self.f.local))
        respawn = list(self.f.respawn)
        m = self.land_creature()
        p = self.f.players[0]
        # 落在身边、等级不超过随行伙伴（新训练家 1 级）。
        self.assertLess(math.dist(m['pos'], p['pos']), 40)
        self.assertEqual(m['level'], 1)
        self.assertEqual(len(self.f.books[0]), 1)
        self.assertEqual(self.f.view(0)['haul'][2:4], ['mon', 'wooper'])
        entry = next(w for w in self.f.view(0)['wild'] if w[0] == m['id'])
        self.assertEqual(entry[17], 1)
        # 等级碾压也不能直投，只能先对战。
        self.f.books[0][0]['level'] = 10
        self.assertEqual(self.f.capture(0, m).reason, '先对战')
        with patch.object(self.f.rng, 'randrange', return_value=0) as roll:
            self.f.act(0, 'throw', m['id'])
            roll.assert_not_called()
        self.assertEqual(self.life.bags[0]['balls'], 10)
        # 好友不能抢。
        self.assertEqual(self.f.capture(1, m).reason, '好友钓上来的')
        self.f.act(1, 'challenge', m['id'])
        self.assertIsNone(self.f.fights[1])
        # 输了回到岸边；赢了趴下，投球收服，弹大号奖励（events 第 10～14 项）。
        self.f.act(0, 'challenge', m['id'])
        self.assertIsNotNone(self.f.fights[0])
        self.f.tick(HOOK_STAY + 5)
        self.f.finish(0, 'loss')
        self.f.close_result(0)
        self.assertIn(m['id'], self.f.wild)
        self.assertGreater(m['hooked'], self.f.now)
        self.f.act(0, 'challenge', m['id'])
        self.f.finish(0, 'victory')
        self.f.close_result(0)
        self.assertTrue(self.f.capture(0, m).down)
        self.f.cooldown[0] = 0
        with patch.object(self.f.rng, 'randrange', return_value=0):
            self.f.act(0, 'throw', m['id'])
        self.assertEqual(len(self.f.books[0]), 2)
        event = self.f.events[0]
        self.assertEqual(event[1], 'caught')
        self.assertTrue(event[10])
        self.assertFalse(event[14])
        self.assertNotIn(m['id'], self.f.wild)
        # 不占野外名额，也不补位。
        self.assertEqual(sum(map(len, self.f.local)), population)
        self.assertEqual(self.f.respawn, respawn)
        self.f.tick(.2)
        self.assertFalse(self.f.hooked)
        # 投球收服不重复记 gains（投球动画自己弹奖励）。
        self.assertIsNone(self.f.gains[0])

    def test_very_rare_catch_flags_big_reward(self):
        m = self.land_creature(key='dratini', tier='very-rare')
        self.assertEqual(m['rank'], 5)
        self.assertEqual(self.f.view(0)['haul'][6],'very-rare')
        self.f.act(0, 'challenge', m['id'])
        self.f.finish(0, 'victory')
        self.f.close_result(0)
        self.f.cooldown[0] = 0
        with patch.object(self.f.rng, 'randrange', return_value=0):
            self.f.act(0, 'throw', m['id'])
        self.assertTrue(self.f.events[0][14])
        self.assertEqual('very-rare',self.f.events[0][15])

    def test_rare_catch_stays_blue(self):
        m = self.land_creature(key='krabby',tier='rare')
        self.assertEqual(3,m['rank'])
        self.assertEqual('rare',self.f.view(0)['haul'][6])
        self.f.act(0,'challenge',m['id'])
        self.f.finish(0,'victory')
        self.f.close_result(0)
        self.f.cooldown[0]=0
        with patch.object(self.f.rng,'randrange',return_value=0):
            self.f.act(0,'throw',m['id'])
        self.assertEqual('caught',self.f.events[0][1])
        self.assertFalse(self.f.events[0][14])
        self.assertEqual('rare',self.f.events[0][15])

    def test_no_balls_still_fights(self):
        self.life.bags[0]['balls'] = 0
        m = self.land_creature()
        self.assertIn('没球', self.f.view(0)['haul'][5])
        self.f.act(0, 'challenge', m['id'])
        self.assertIsNotNone(self.f.fights[0])
        self.f.finish(0, 'victory')
        self.assertEqual(self.f.results[0]['refill'], 1)

    def test_hooked_lands_away_from_battle_cells(self):
        # 钓上岸的伙伴不落在对战地点旁边一格以内（spacing.battle_cells）：假装玩家左边那格是对战地点。
        from unittest.mock import patch
        from field import wild
        cx, cy = cell(self.f.players[0]['pos'])
        with patch.object(wild, 'battle_cells', lambda z: frozenset({(cx-1, cy)})):
            m = self.land_creature()
        q = cell(m['pos'])
        self.assertGreater(max(abs(q[0]-(cx-1)), abs(q[1]-cy)), 1)

    def test_shop_ball_counts_as_having_a_ball(self):
        # 精灵球用完、但背包里选着青羽球（shop.py）：提示照常是「打倒它再投球」。
        self.life.bags[0].update(balls=0, ball_feather=3, ballPick='ball_feather')
        self.land_creature()
        self.assertEqual(self.f.view(0)['haul'][5], '打倒它再投球')

    def test_hold_splashes_away(self):
        with patch.object(Field, 'ch4_holding', lambda f, i: i == 0):
            coins = self.life.coins[0]
            line, inputs = self.hook(catch=('common', 'wooper', 2, 5))
            self.play(0, line, inputs)
        self.assertFalse(self.f.hooked)
        self.assertFalse(any(m.get('hooked') for m in self.f.wild.values()))
        self.assertEqual(self.life.coins[0], coins + 5)
        self.assertIn('跳回水里', self.f.notices[0][1])
        self.assertEqual(self.f.view(0)['haul'][2], 'gone')

    def test_ignored_creature_despawns(self):
        respawn = list(self.f.respawn)
        population = sum(map(len, self.f.local))
        m = self.land_creature()
        self.assertEqual(sum(map(len, self.f.local)), population + 1)
        self.f.tick(HOOK_STAY - 5)
        self.assertIn(m['id'], self.f.wild)
        self.f.tick(6)
        self.assertNotIn(m['id'], self.f.wild)
        self.assertFalse(self.f.hooked)
        self.assertEqual(sum(map(len, self.f.local)), population)
        self.assertEqual(self.f.respawn, respawn)
        self.assertIn('跳回了水里', self.f.notices[0][1])

    def test_knocked_down_hooked_creature_gets_up_without_respawn(self):
        m = self.land_creature()
        respawn = list(self.f.respawn)
        self.f.act(0, 'challenge', m['id'])
        self.f.finish(0, 'victory')
        self.f.close_result(0)
        self.f.tick(30)
        self.assertNotIn(m['id'], self.f.wild)
        self.assertEqual(self.f.respawn, respawn)

    def test_coop_seats_fish_independently(self):
        a, _ = self.hook(0, catch=('loot', 'coins', 3))
        b = self.cast(1)
        # 0 号在拉线，1 号的浮漂照常走、照样能走路。
        self.f.now = b['bite']
        self.f.act(1, 'reel', None)
        self.assertEqual(b['phase'], 'fight')
        self.assertEqual(a['phase'], 'fight')
        # 1 号拿 0 号的钓线 id 发输入没用。
        self.f.act(1, 'fish', [a['id'], 0, a['sim'].key])
        self.assertEqual(a['sim'].done, 0)
        self.f.act(1, 'reel', 'cut')
        self.f.act(1, 'axis', [0, -1])
        y = self.f.players[1]['pos'][1]
        self.f.tick(.3)
        self.assertLess(self.f.players[1]['pos'][1], y)
        self.assertIs(self.life.lines[0], a)
        # 断线只丢自己这条线，不发奖励。
        self.f.stop(0)
        self.assertIsNone(self.life.lines[0])
        self.assertIsNone(self.f.view(0)['haul'])

    def test_save_round_trip_keeps_hooked(self):
        from rooms import saves
        from rooms.room import Room
        import tempfile, pathlib
        m = self.land_creature()
        with tempfile.TemporaryDirectory() as d:
            r = Room()
            r.game.field = self.f
            r.game.solo = False
            r.tokens = ['a', 'b']
            r.path = pathlib.Path(d) / 'X.gz'
            snap = saves.snapshot(r)
            back = [w for w in snap['monsters'] if w['id'] == m['id']]
            self.assertTrue(back and back[0]['hooked'])


    def test_release_waits_for_the_line(self):
        # 评审 E6：钓线还在（等咬钩、拉线中）时放生被拒绝，提示「先收线」，线和香饵都还在；收了线才能放。
        from battle.encounter import member
        for n in range(3):
            self.f.add_mon(0, member('pichu', 3, 9))
        extra = len(self.f.books[0]) - 1
        for phase in ('wait', 'fight'):
            line = self.cast(0, bait=True) if phase == 'wait' else self.hook(0, bait=True)[0]
            self.assertEqual(phase, line['phase'])
            self.assertEqual(0, self.life.bags[0]['bait'])
            self.f.act(0, 'team', ['release', [extra]])
            self.assertFalse(self.f.books[0][extra].get('released'), phase)
            self.assertEqual('先收线。', self.f.notices[0][1], phase)
            self.f.tick(.075)
            self.assertIs(line, self.life.lines[0], phase)
            # 报价也说明原因，确认框不会停在「正在估算」。
            self.f.act(0, 'team', ['quote', [extra], self.f.party[0].copy(), 3])
            self.assertEqual('先收线。', self.f.quotes[0]['error'])
            self.f.stop(0)
        self.f.act(0, 'team', ['release', [extra]])
        self.assertTrue(self.f.books[0][extra].get('released'))

    def test_restart_refunds_the_bait_of_a_dropped_line(self):
        # 评审 E5：线不存档。重启 / 读档时还在水里的线（等咬钩、拉线中）用掉的香饵要退回来；没带香饵的线不退。
        import tempfile, pathlib
        from rooms import saves
        from rooms.room import Room
        self.life.bags[0]['bait'] = 3
        self.life.cast(self.f, 0, self.z, self.x, self.y)
        self.assertTrue(self.life.lines[0]['bait'])
        self.assertEqual(2, self.life.bags[0]['bait'])
        line, _ = self.hook(1, bait=True)          # 2 号位：带香饵、正在拉线
        self.assertEqual(0, self.life.bags[1]['bait'])
        with tempfile.TemporaryDirectory() as d:
            r = Room()
            r.game.field = self.f
            r.game.solo = False
            r.tokens = ['a', 'b']
            r.path = pathlib.Path(d) / 'X.gz'
            r.save()
            # 活着的房间不受影响：线还在，背包还是扣过的数。
            self.assertEqual([2, 0], [b['bait'] for b in self.life.bags])
            back = Room()
            back.path = r.path
            self.assertTrue(saves.restore(back, 'a'))
            life = back.game.field.life
            self.assertEqual([None, None], life.lines)
            self.assertEqual([3, 1], [b['bait'] for b in life.bags])
            # 上限：背包已满时不超过上限；不带香饵的线不退。
            from activities.life import ITEMS
            self.f.stop(0)
            self.f.stop(1)
            self.life.bags[0].update(bait=ITEMS['bait'][1], autoBait=True)
            self.life.lines[0] = dict(self.life.lines[1] or {}, bait=True)
            self.life.bags[1].update(bait=0, autoBait=False)
            self.life.cast(self.f, 1, self.z, self.x + 3, self.y)
            self.assertFalse(self.life.lines[1]['bait'])
            self.assertEqual([ITEMS['bait'][1], 0], [b['bait'] for b in self.life.saved_bags()])

    def test_restore_drops_hooked_with_a_bad_owner(self):
        # 评审 E1：存档里钓上岸的伙伴 owner 缺失或不是 0 / 1，读档时整只丢掉；视图和 tick 都不抛错。
        import gzip, json, tempfile, pathlib
        from rooms import saves
        from rooms.room import Room
        m = self.land_creature()
        with tempfile.TemporaryDirectory() as d:
            r = Room()
            r.game.field = self.f
            r.game.solo = False
            r.tokens = ['a', 'b']
            r.path = pathlib.Path(d) / 'X.gz'
            r.save()
            v = json.loads(gzip.decompress(r.path.read_bytes()))
            for bad in ('gone', None, 'x', [], {}, True, 2, -1, 10 ** 400, 1):
                for w in v['monsters']:
                    if w['id'] == m['id']:
                        if bad == 'gone': w.pop('owner', None)
                        else: w['owner'] = bad
                r.path.write_bytes(gzip.compress(json.dumps(v).encode()))
                back = Room()
                back.path = r.path
                self.assertTrue(saves.restore(back, 'a'))
                f = back.game.field
                kept = m['id'] in f.wild
                # 只有真正的整数 1 能留下（True 也等于 1，但它不是座位号）。
                self.assertEqual(kept, type(bad) is int and bad == 1, repr(bad))
                self.assertEqual(kept, m['id'] in f.hooked, repr(bad))
                f.view(0)
                f.view(1)
                f.now += HOOK_STAY + 1
                f.tick(.075)


class RoomFaultIsolation(unittest.IsolatedAsyncioTestCase):
    async def test_one_room_tick_error_closes_only_that_room(self):
        # 评审 E1：rooms.loop 里一个房间 tick 抛错：记日志、关掉这个房间（断开连接、不存档），别的房间照常跑。
        import asyncio, tempfile
        from collections import Counter
        from rooms.room import join, loop
        from test_growth import Peer
        with tempfile.TemporaryDirectory() as d, patch.dict('os.environ', PROLOGUE_DATA=d):
            app = dict(rooms={}, creates=Counter(), lan=None, direct=None)
            peers = [Peer(), Peer()]
            seats = [await join(app, p, dict(code=''), 'ip%d' % n) for n, p in enumerate(peers)]
            for s in seats:
                g = s.room.game
                g.solo = True
                g.act(0, dict(rev=g.revision, action='ok', value=dict(name='小', look=0)))
                g.choose(0, [0])
            bad, good = (s.room for s in seats)
            saved = []
            bad.save = lambda *a, **k: saved.append(1)
            ticks = []
            def boom(dt):
                raise TypeError('broken state')
            bad.game.tick = boom
            real = good.game.tick
            good.game.tick = lambda dt: (ticks.append(dt), real(dt))[1]
            task = asyncio.create_task(loop(app))
            try:
                with self.assertLogs(level='ERROR') as logs:
                    for _ in range(40):
                        await asyncio.sleep(.02)
                        if ticks and bad not in app['rooms'].values():
                            break
                n = len(ticks)
                await asyncio.sleep(.2)
            finally:
                task.cancel()
                await asyncio.gather(task, return_exceptions=True)
            self.assertNotIn(bad, app['rooms'].values())
            self.assertIn(good, app['rooms'].values())
            self.assertTrue(peers[0].closed)
            self.assertFalse(peers[1].closed)
            self.assertEqual([None, None], bad.clients)
            self.assertEqual([], saved)
            self.assertGreater(len(ticks), n)
            self.assertTrue(any('Room tick failed' in line for line in logs.output))


class GainTest(unittest.TestCase):
    def test_befriend_and_gifts_report_a_gain(self):
        f = Field([dict(partner=0), dict(partner=1)], True, seed=3)
        f.add_mon(0, dict(f.books[0][0], key='wooper', form='wooper', level=3), source='befriend', rare=True)
        g = f.view(0)['gain']
        self.assertEqual(g[2:4], ['wooper', 3])
        self.assertTrue(g[5])
        self.assertEqual(g[8:], ['befriend', True, 'very-rare'])
        serial = g[0]
        f.add_mon(0, dict(f.books[0][0], key='wooper', form='wooper', level=2))
        g = f.view(0)['gain']
        self.assertGreater(g[0], serial)
        self.assertFalse(g[5])
        f.now += 9
        self.assertIsNone(f.view(0)['gain'])


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class HaulCardPerRoom(unittest.TestCase):
    def test_room_switch_resets_the_haul_baseline(self):
        # 评审 C7：收获序号按房间记。换房间后第一次视图重新当基准：不弹旧房间那张，也不吞新房间的第一张。
        web = Path(__file__).parents[1] / 'web'
        script = """
          let shown=0
          const node=()=>({textContent:''})
          const card={dataset:{},offsetWidth:1,classList:{add:k=>{if(k==='show')shown++},remove(){}},querySelector:node}
          globalThis.document={getElementById:id=>id==='haulCard'?card:null,createElement:()=>card,body:{appendChild(){}}}
          const f=await import(%s)
          const h=n=>[n,0,'loot','coins',1,'x']
          const out=[]
          f.update(null,h(5)); out.push(shown)      // 刚连上：当基准
          f.update(null,h(6)); out.push(shown)      // 新收获：弹
          f.forget()                                 // 换到另一个存档
          f.update(null,h(2)); out.push(shown)      // 那边的旧收获：不弹
          f.update(null,h(3)); out.push(shown)      // 那边的第一张新收获：弹
          console.log(JSON.stringify(out))
        """ % json.dumps((web / 'fishing.js').as_uri())
        out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual('', out.stderr)
        self.assertEqual([0, 1, 1, 2], json.loads(out.stdout))
        field = (web / 'field.js').read_text(encoding='utf-8')
        body = field[field.index('export function room('):field.index('export function reset(')]
        self.assertIn('fishing.forget()', body)
        self.assertIn('lastGain=null', body)
        self.assertIn('field.room(code)', (web / 'game.js').read_text(encoding='utf-8'))


if __name__ == '__main__':
    unittest.main()


class JournalWhileReeling(unittest.TestCase):
    """拉线时日志按钮和 J 键都不开日志：否则 Esc 会剪线却关不掉日志（评审 C10）。"""

    def test_journal_is_locked_while_fishing(self):
        web = Path(__file__).resolve().parents[1] / 'web'
        field = (web / 'field.js').read_text(encoding='utf-8')
        game = (web / 'game.js').read_text(encoding='utf-8')
        self.assertIn("$('fieldMenu').disabled=$('atlas').disabled=$('journalQuick').disabled=!!cast", field)
        keyboard = game.index('if (field.reelActive())')
        self.assertLess(keyboard, game.index("MENU_KEYS[k] && $('fieldMenu')", keyboard))
        self.assertIn("if (k === 'escape') tapIf('cutLine')", game[keyboard:])
