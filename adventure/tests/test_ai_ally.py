"""单人模式：AI 同伴加入野外对战。Run with python3 -m unittest -v test_ai_ally.py."""
import asyncio
import unittest

from battle.encounter import Encounter, member
from rooms.room import Room
from battle.trials import active_slots
from field.wild import HOME, WILD_ALLY_HEALTH, WILD_ALLY_STRENGTH, wild_health


class Peer:
    closed = False


class AiAlly(unittest.IsolatedAsyncioTestCase):
    def open(self, solo=True):
        self.room = Room()
        self.room.clients[0] = Peer()
        game = self.room.game
        if solo:
            game.start_solo(game.revision, dict(name='小岚', look=0))
            game.choose(0, [0])
        else:
            self.room.clients[1] = Peer()
            for i in range(2):
                game.act(i, dict(rev=game.revision, action='ok', value=dict(name='小'+str(i), look=i)))
            for i in range(2):
                game.choose(i, [i])
        f = self.field = game.field
        self.ident = max(f.wild)-1
        for ident in (self.ident, self.ident-1):
            # 固定对手：随机抽到会催眠、下毒的高级伙伴时，对战的长短和胜负都不稳定。
            f.wild[ident].update(key='sentret', level=2, rank=2)
        for p in f.players:
            p['pos'] = HOME.copy()
        self.room.presence()
        return f

    async def asyncTearDown(self):
        self.room.close_matches()

    def play(self, action, value=None):
        g = self.room.game
        g.act(0, dict(rev=g.revision_for(0), action=action, value=value))

    def test_the_companion_grows_with_you(self):
        """你的队伍长大了，她出战的几只跟到平均等级减一，也会进化；她更强时不动。"""
        f = self.open()
        for key in ('pichu', 'marill'):
            f.add_mon(0, member(key, 9, 9))
        f.books[0][0] = member(f.books[0][0]['key'], 10, 9)
        f.mate_keeps_pace()
        mate = f.books[1][0]
        self.assertEqual(8, mate['level'])
        self.assertNotEqual(mate['key'], mate['form'])
        self.assertEqual(mate['form'], f.players[1]['lead'])
        f.books[1][0]['level'] = 12
        f.mate_keeps_pace()
        self.assertEqual(12, f.books[1][0]['level'])

    def test_companion_fights_from_the_start(self):
        f = self.open()
        self.play('challenge', self.ident)
        fight = f.fights[0]
        self.assertIsInstance(fight, Encounter)
        self.assertIs(f.fights[1], fight)
        self.assertEqual(fight.seats, [0, 1])
        self.assertEqual(self.room.count_matches(), 1)
        # 同伴没有页面：不用等它载入，出牌交给裁判里的 AI。
        self.assertEqual(fight.game.meta['loaded'], [False, True])
        self.assertEqual(fight.game.meta['mounted'], [False, True])
        self.assertEqual(fight.game.assist, [False, True])
        foe = fight.game.spec['parties'][1][0]
        self.assertAlmostEqual(foe['health'], wild_health(len(active_slots(f, 0)), f.books[0][0]['level'])*WILD_ALLY_HEALTH)
        self.assertEqual(foe['strength'], WILD_ALLY_STRENGTH)
        self.room.presence()
        self.assertEqual(fight.game.assist, [False, True])
        # 画面从一开始就按双人显示，不会提示「等好友载入」。
        scene = f.view(0)
        self.assertTrue(scene['coop'])
        self.assertFalse(scene['joining'])

    def test_two_players_and_absent_companions_are_unchanged(self):
        f = self.open(solo=False)
        self.play('challenge', self.ident)
        self.assertIsNone(f.fights[1])
        self.assertNotIn('strength', f.fights[0].game.spec['parties'][1][0])
        # 单人模式：同伴在别的区域，或者第三章离队练习时，还是自己打，野生伙伴也不加强。
        for away in ('region', 'rival'):
            f = self.open()
            if away == 'region':
                f.players[1]['region'] = 5
            else:
                f.ch3['rival']['away_until'] = f.now+60
            self.play('challenge', self.ident)
            self.assertEqual(f.fights[0].seats, [0], away)
            self.assertIsNone(f.fights[1], away)
            self.assertNotIn('strength', f.fights[0].game.spec['parties'][1][0])

    def test_every_ending_frees_the_companion(self):
        for outcome in ('victory', 'loss', 'draw', 'error', 'retreat'):
            f = self.open()
            self.play('challenge', self.ident)
            f.fights[0].game.joined = True
            before = [f.books[i][0]['xp'] for i in (0, 1)]
            f.finish(0, outcome)
            self.assertEqual(f.fights, [None, None], outcome)
            self.assertFalse(any(p['battling'] for p in f.players), outcome)
            self.assertIsNone(f.results[1], outcome)
            self.assertEqual(f.results[0] is None, outcome == 'retreat', outcome)
            grew = [f.books[i][0]['xp'] > before[i] for i in (0, 1)]
            self.assertEqual(grew, [outcome == 'victory']*2, outcome)
            if outcome == 'victory':
                self.assertEqual(f.wild[self.ident]['down_team'], [0])
            # 结束后能马上和同伴一起再打一场。
            self.play('ok')
            self.play('challenge', self.ident-1)
            self.assertEqual(f.fights[0].seats, [0, 1], outcome)

    async def running(self, f, match):
        # 战斗名额可能还被上一条测试正在收尾的对战占着，那一拍不会开新进程：等名额空出来。
        for _ in range(200):
            if match.process:
                return match.process
            await asyncio.sleep(.05)
            await f.advance(0)
        self.fail('战斗进程一直没有起来')

    async def test_real_battle_runs_to_the_end(self):
        f = self.open()
        self.play('challenge', self.ident)
        match = f.fights[0].game
        match.spec['parties'][1][0].update(health=3, strength=.2)  # 不痛，一定打得赢
        self.play('load')
        await f.advance(0)
        proc = await self.running(f, match)
        frame = match.frame(0)
        self.assertTrue(match.joined)
        self.assertEqual(frame['state']['mode'], '2v1')
        foe = frame['state']['units']['opponent_0']
        self.play('mount', match.id)
        helped = False
        for _ in range(4000):
            await f.advance(0)
            if not f.fights[0]:
                break
            packet = match.frame(0)
            for e in packet['events'] if packet else ():
                if str(e.get('source_id', e.get('attacker_id', ''))).startswith('a2'):
                    helped = True
        await proc.wait()
        self.assertIsNone(f.fights[0], '对战应该能打完')
        self.assertGreater(foe['max_hp'], 0)
        self.assertTrue(helped, '同伴真的在打')
        self.assertEqual(f.results[0]['result'], 'victory')
        self.assertIsNone(f.results[1])
        self.assertGreater(f.books[1][0]['xp'], 0)
        self.assertEqual(f.fights, [None, None])

    async def test_companion_plays_its_own_cards(self):
        # 同伴的 AI 在体力低于一半又被盯上时开护盾（tactics.shield_hp_threshold）：
        # 对手打不倒、玩家先倒下，它就一定会被压到半血以下，中间有好几下的余地出牌。
        f = self.open()
        self.play('challenge', self.ident)
        match = f.fights[0].game
        match.spec['parties'][1][0].update(health=60)
        match.spec['parties'][0][0]['health'] = .3
        match.join_party[0]['health'] = 3
        self.play('load')
        await f.advance(0)
        proc = await self.running(f, match)
        self.play('mount', match.id)
        played = False
        for _ in range(1500):
            await f.advance(0)
            packet = match.frame(0)
            played = bool(packet) and any(e.get('type') == 'card_played' and e.get('side') == 'a2'
                                          for e in packet['events'])
            if played or not f.fights[0]:
                break
        self.play('retreat')
        await f.advance(0)
        await proc.wait()
        self.assertTrue(played, '同伴的出牌 AI 开着')

    async def first_hit(self, strength):
        f = self.open()
        self.play('challenge', self.ident)
        match = f.fights[0].game
        match.spec['parties'][1][0].update(strength=strength, health=50)
        for mon in match.spec['parties'][0]+match.join_party:
            mon['health'] = 100  # 伤害不会被剩余体力封顶
        self.play('load')
        await f.advance(0)
        self.play('mount', match.id)
        hit = 0
        for _ in range(1500):
            await f.advance(0)
            packet = match.frame(0)
            hits = [e['amount'] for e in packet['events'] if e.get('type') == 'damage'
                    and str(e.get('source_id', '')).startswith('opponent')] if packet else []
            if hits:
                hit = max(hits)
                break
        proc = await self.running(f, match)
        self.play('retreat')
        await f.advance(0)
        if proc:
            await proc.wait()
        return hit

    async def test_wild_strength_reaches_the_referee(self):
        # 攻击倍率以前在野外对战里会被忽略：加强一百倍后，野生伙伴的第一下要明显更痛。
        weak, strong = await self.first_hit(1), await self.first_hit(100)
        self.assertGreater(weak, 0)
        self.assertGreater(strong, weak*10)


if __name__ == '__main__':
    unittest.main()
