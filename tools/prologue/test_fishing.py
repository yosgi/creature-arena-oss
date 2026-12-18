"""钓鱼：假咬钩、咬钩窗口、拉线小游戏的服务端重放、收获表、钓上岸的伙伴（只能先对战再投球）。"""
import json
import math
import shutil
import subprocess
from pathlib import Path
import unittest
from random import Random
from unittest.mock import patch

import fishing
from fishing import Reel, params, bot, outcome, schedule, bits_ok, DT, MAX_TICKS, LEAD, BATCH
from life import PIERS
from regions import center, cell
from wild import Field, HOOK_STAY



def winning(tier, bait, start=1):
    """找一个普通玩家（bot）能赢的种子，返回 (种子, 输入)。"""
    for s in range(start, start + 200):
        result, inputs = bot(s, params(tier, bait), react=1)
        if result == 'win':
            return s, inputs
    raise AssertionError('no winning seed')


class ReelTest(unittest.TestCase):
    def test_deterministic_and_bounded(self):
        p = params('common', False)
        a, b = Reel(99, p), Reel(99, p)
        rng = Random(3)
        for _ in range(MAX_TICKS):
            hold = rng.random() < .5
            self.assertEqual(a.step(hold), b.step(hold))
            self.assertEqual((a.fish, a.zone, a.progress), (b.fish, b.zone, b.progress))
            self.assertTrue(0 <= a.fish <= 1000 and 0 <= a.zone <= 1000 - a.size and 0 <= a.progress <= 1000)
            if a.result:
                break
        self.assertIsNotNone(a.result)

    def test_timeout_and_lose(self):
        # 进度既不涨也不掉：撑满 10 秒判超时。
        p = params('loot', False)
        p[5] = p[6] = 0
        sim = Reel(5, p)
        while not sim.result:
            sim.step(0)
        self.assertEqual((sim.result, sim.t), ('timeout', MAX_TICKS))
        # 一直按住、框贴在顶上：鱼大多不在框里，进度掉光。
        lost = 0
        for s in range(1, 60):
            sim = Reel(s, params('rare', False))
            while not sim.result:
                sim.step(1)
            lost += sim.result == 'lose'
        self.assertGreater(lost, 30)

    def test_difficulty_by_tier_and_bait(self):
        # 同一个普通玩家：杂物最好拉，稀有最难；香饵让框变大、更好拉。
        def rate(tier, bait):
            wins = sum(bot(s, params(tier, bait), react=4, noise=Random(s))[0] == 'win' for s in range(1, 201))
            return wins / 200
        loot, common, rare = rate('loot', 0), rate('common', 0), rate('rare', 0)
        self.assertGreater(loot, common)
        self.assertGreater(common, rare)
        self.assertGreater(rate('rare', 1), rare)
        self.assertGreater(loot, .85)
        self.assertLess(rare, .4)
        self.assertGreater(params('rare', 1)[4], params('rare', 0)[4])
        # 拉线 5～10 秒：最快也要 5 秒左右（满分玩家），最长 10 秒。
        _, inputs = winning('loot', 0)
        self.assertGreaterEqual(len(inputs) * DT, 4)
        self.assertLessEqual(MAX_TICKS * DT, 10)

    def test_schedule(self):
        rng = Random(1)
        for _ in range(500):
            nibbles, bite, window = schedule(rng, False)
            self.assertTrue(1 <= len(nibbles) <= 3)
            self.assertEqual(nibbles, sorted(nibbles))
            self.assertGreater(bite, nibbles[-1] + .8)
            self.assertEqual(window, .8)
        self.assertEqual(schedule(rng, True)[2], 1.2)

    def test_outcome_table(self):
        for bait, rare_rate in ((False, .03), (True, .10)):
            rng = Random(11)
            draws = [outcome(rng, bait, False, False) for _ in range(20000)]
            tiers = [d[0] for d in draws]
            self.assertAlmostEqual(tiers.count('rare') / 20000, rare_rate, delta=.01)
            self.assertAlmostEqual(tiers.count('common') / 20000, .35, delta=.015)
            self.assertAlmostEqual(tiers.count('loot') / 20000, 1 - .35 - rare_rate, delta=.015)
            items = {d[1] for d in draws if d[0] == 'loot'}
            self.assertEqual(items, {'coins', 'bait', 'bread', 'balls'})
            self.assertEqual({d[1] for d in draws if d[0] == 'common'}, {'wooper', 'marill'})
            self.assertEqual({d[1] for d in draws if d[0] == 'rare'}, {'dratini'})
        rng = Random(2)
        self.assertEqual({outcome(rng, True, True, True)[1] for _ in range(3000)} - {'shellder', 'kabuto', 'coins', 'bait', 'bread', 'balls'},
                         {'lapras'})

    def test_browser_simulation_matches(self):
        """web/fishing.js 的 Reel 和这里逐拍一致（同一种子、同一串输入）。"""
        import json, shutil, subprocess
        from pathlib import Path
        node = shutil.which('node')
        if not node:
            self.skipTest('node not installed')
        cases = []
        for n, tier in enumerate(('loot', 'common', 'rare')):
            for bait in (False, True):
                seed = 12345 + n * 7 + bait
                rng = Random(seed)
                inputs = [int(rng.random() < .55) for _ in range(MAX_TICKS)]
                sim = Reel(seed, params(tier, bait))
                trace = []
                for h in inputs:
                    sim.step(h)
                    trace.append([sim.fish, sim.zone, sim.vel, sim.progress])
                    if sim.result:
                        break
                cases.append(dict(seed=seed, p=params(tier, bait), inputs=inputs, trace=trace, result=sim.result))
        web = (Path(__file__).resolve().parent / 'web' / 'fishing.js').as_uri()
        script = ("import(%s).then(({Reel})=>{const cases=JSON.parse(require('fs').readFileSync(0,'utf8'));"
                  "console.log(JSON.stringify(cases.map(c=>{const s=new Reel(c.seed,c.p),t=[];"
                  "for(const h of c.inputs){s.step(h);t.push([s.fish,s.zone,s.vel,s.progress]);if(s.result)break}"
                  "return {trace:t,result:s.result}})))})") % json.dumps(web)
        out = subprocess.run([node, '-e', script], input=json.dumps(cases), capture_output=True, text=True, timeout=30)
        self.assertEqual(out.returncode, 0, out.stderr)
        for case, got in zip(cases, json.loads(out.stdout)):
            self.assertEqual(got['trace'], case['trace'])
            self.assertEqual(got['result'], case['result'])

    def test_bits_ok(self):
        good = [1, 0, 24, (1 << 24) - 1]
        self.assertTrue(bits_ok(good))
        for bad in ([1, 0, 25, 0], [1, 0, 0, 0], [1, -1, 3, 0], [1, 0, 3, 8], [1, 0, 3, -1], [True, 0, 3, 0],
                    [1, 0.0, 3, 0], [1, 0, 3, float('nan')], [1, 0, 3], 'x', None, {'win': True},
                    [1, MAX_TICKS + 1, 3, 0], [1, 0, 3, 0, 0], list(range(10000))):
            self.assertFalse(bits_ok(bad), bad)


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
        seed, inputs = winning(tier or catch[0], bait)
        line.update(seed=seed, params=params(tier or catch[0], bait), sim=Reel(seed, params(tier or catch[0], bait)))
        return line, inputs

    def play(self, i, line, inputs, step=.25):
        """按墙钟节奏回传输入：每次时间前进 step 秒，发从服务端确认的那一拍起的一包。"""
        sent = 0
        while self.life.lines[i] is line and sent < 400:
            sent += 1
            self.f.now += step
            self.life.budget[i] = fishing.BUDGET
            ack = line['sim'].t
            chunk = inputs[ack:ack + BATCH]
            if not chunk:
                chunk = [0]
            bits = sum(b << k for k, b in enumerate(chunk))
            self.f.act(i, 'fish', [line['id'], ack, len(chunk), bits])
        return line['sim'].result

    def test_nibble_spooks(self):
        line = self.cast()
        self.f.now = line['nibbles'][0] + .1
        self.f.act(0, 'reel', None)
        self.assertIsNone(self.life.lines[0])
        self.assertIn('吓跑', self.f.notices[0][1])
        line = self.cast()
        self.f.now = line['cast'] + .2
        self.f.act(0, 'reel', None)
        self.assertIsNone(self.life.lines[0])
        self.assertIn('提早', self.f.notices[0][1])
        self.assertEqual(len(self.f.books[0]), 1)

    def test_bite_window_and_grace(self):
        for bait, window in ((False, .8), (True, 1.2)):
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
        self.assertEqual(v['game']['seed'], line['seed'])
        self.assertEqual(v['game']['p'], line['params'])
        self.assertEqual(v['game']['ack'], 0)
        self.assertEqual(v['game']['holds'], '')
        # 好友看得到浮漂在拉线，但拿不到种子；收获在服务端，客户端不知道。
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
            self.f.act(0, 'fish', [line['id'], 0, BATCH, (1 << BATCH) - 1])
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
        # 一直按着：服务端按同样输入重放，跟本地模拟结果一致。
        local = Reel(line['seed'], line['params'])
        while not local.result:
            local.step(1)
        result = self.play(0, line, [1] * MAX_TICKS)
        self.assertEqual(result, local.result)
        self.assertNotEqual(result, 'win')
        # 客户端不再回传：墙钟过了上限，服务端按松开补齐，照样判定，不给东西。
        line, _ = self.hook(catch=('common', 'wooper', 2, 5))
        self.f.now = line['start'] + MAX_TICKS * DT + fishing.SLACK
        self.f.tick(.075)
        self.assertIsNone(self.life.lines[0])
        self.assertNotEqual(line['sim'].result, 'win')
        self.assertFalse(self.f.hooked)
        self.assertEqual(len(self.f.books[0]), 1)

    def test_cheating_input_rejected(self):
        line, inputs = self.hook(catch=('rare', 'dratini', 2, 5))
        sim = line['sim']
        # 坏包：类型、范围、id 不对，NaN、巨型数组、自称赢了——都不抛异常，也不推进。
        for bad in ([line['id'], 0, 3, float('nan')], [line['id'], 0, 3, True], [line['id'] + 1, 0, 3, 7],
                    [line['id'], 0, 99, 1], [line['id'], -1, 3, 1], list(range(5000)), {'result': 'win'},
                    'win', None, [line['id'], 0, 3, 2 ** 80], [str(line['id']), 0, 3, 1]):
            self.life.budget[0] = fishing.BUDGET
            self.f.act(0, 'fish', bad)
            self.f.act(0, 'reel', bad)
        self.assertEqual((sim.t, line['phase']), (0, 'fight'))
        # 比墙钟快：一口气发完也只收墙钟允许的 LEAD 拍。
        for start in range(0, MAX_TICKS, BATCH):
            self.life.budget[0] = fishing.BUDGET
            self.f.act(0, 'fish', [line['id'], start, BATCH, (1 << BATCH) - 1])
        self.assertEqual(sim.t, LEAD)
        self.assertEqual(self.f.view(0)['lines'][0]['game']['holds'], '1' * LEAD)
        # 跳拍的包丢掉；重叠的部分不能改写已经算过的拍子。
        self.f.now += 1
        self.life.budget[0] = fishing.BUDGET
        self.f.act(0, 'fish', [line['id'], sim.t + 1, 3, 7])
        self.assertEqual(sim.t, LEAD)
        before = (sim.zone, sim.vel)
        self.f.act(0, 'fish', [line['id'], 0, LEAD, 0])
        self.assertEqual((sim.t, sim.zone, sim.vel), (LEAD, *before))
        # 限流：令牌用完的包直接丢。
        self.life.budget[0] = 0
        self.f.act(0, 'fish', [line['id'], sim.t, 2, 3])
        self.assertEqual(sim.t, LEAD)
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
        self.f.tick(fishing.MAX_TICKS * DT + fishing.SLACK + 1)
        self.assertEqual(self.life.coins[0], coins)

    def test_tick_never_raises_on_garbage(self):
        line, _ = self.hook()
        for bad in ([None] * 4, [line['id'], None, 1, 0], [line['id'], 0, 1, [1]], [{}] * 4, [line['id'], 0, 1, 1e308]):
            self.life.budget[0] = fishing.BUDGET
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

    def test_rare_catch_flags_big_reward(self):
        m = self.land_creature(key='dratini', tier='rare')
        self.assertEqual(m['rank'], 5)
        self.f.act(0, 'challenge', m['id'])
        self.f.finish(0, 'victory')
        self.f.close_result(0)
        self.f.cooldown[0] = 0
        with patch.object(self.f.rng, 'randrange', return_value=0):
            self.f.act(0, 'throw', m['id'])
        self.assertTrue(self.f.events[0][14])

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
        import wild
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
        self.f.act(1, 'fish', [a['id'], 0, 3, 7])
        self.assertEqual(a['sim'].t, 0)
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
        import saves
        from rooms import Room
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
        from encounter import member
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
        import saves, tempfile, pathlib
        from rooms import Room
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
            from life import ITEMS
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
        import saves, gzip, json, tempfile, pathlib
        from rooms import Room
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
        from rooms import join, loop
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
        self.assertEqual(g[8:], ['befriend', True])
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
        web = Path(__file__).parent / 'web'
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
        web = Path(__file__).resolve().parent / 'web'
        field = (web / 'field.js').read_text(encoding='utf-8')
        game = (web / 'game.js').read_text(encoding='utf-8')
        self.assertIn("$('tripButton').disabled=!!cast", field)
        j = [l for l in game.splitlines() if "k==='j'" in l]
        self.assertEqual(1, len(j), j)
        self.assertIn('reelActive', j[0])
        cut = [l for l in game.splitlines() if "k === 'escape' || k === 'b'" in l and 'reelActive' in l]
        self.assertEqual(1, len(cut), cut)
        self.assertIn("dialog[open]", cut[0])
