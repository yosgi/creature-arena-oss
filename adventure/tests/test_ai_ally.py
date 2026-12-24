"""Solo play: the AI companion joins wild battles. Run with python3 -m unittest -v
test_ai_ally.py.
"""
import asyncio
import unittest

from battle.encounter import Encounter, member
from battle.trials import active_slots
from field.encounters import WILD_ALLY_HEALTH, WILD_ALLY_STRENGTH, wild_health
from rooms.room import Room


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
                game.act(i, dict(rev=game.revision, action='ok',
                                 value=dict(name='小'+str(i), look=i)))
            for i in range(2):
                game.choose(i, [i])
        f = self.field = game.field
        self.ident = max(f.wild)-1
        for ident in (self.ident, self.ident-1):
            # Fixed opponents: a random high-level one with sleep or poison makes length and
            # result of the battle unpredictable.
            f.wild[ident].update(key='sentret', level=2, rank=2)
        for p in f.players:
            p['pos'] = f.wild[self.ident]['pos'].copy()  # beside the one it challenges
        self.room.presence()
        return f

    async def asyncTearDown(self):
        self.room.close_matches()

    def play(self, action, value=None):
        g = self.room.game
        g.act(0, dict(rev=g.revision_for(0), action=action, value=value))

    def test_the_companion_grows_with_you(self):
        """As your team grows, the partners she uses follow to the average level minus one and
        evolve too; when she is stronger nothing changes.
        """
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
        # The companion has no page: do not wait for her to load, and let the AI of the referee
        # play her cards.
        self.assertEqual(fight.game.meta['loaded'], [False, True])
        self.assertEqual(fight.game.meta['mounted'], [False, True])
        self.assertEqual(fight.game.assist, [False, True])
        foe = fight.game.spec['parties'][1][0]
        self.assertAlmostEqual(foe['health'],
                               wild_health(len(active_slots(f, 0)),
                                           f.books[0][0]['level'])*WILD_ALLY_HEALTH)
        self.assertEqual(foe['strength'], WILD_ALLY_STRENGTH)
        self.room.presence()
        self.assertEqual(fight.game.assist, [False, True])
        # The picture shows two trainers from the start, without "waiting for your friend".
        scene = f.view(0)
        self.assertTrue(scene['coop'])
        self.assertFalse(scene['joining'])

    def test_two_players_and_absent_companions_are_unchanged(self):
        f = self.open(solo=False)
        self.play('challenge', self.ident)
        self.assertIsNone(f.fights[1])
        self.assertNotIn('strength', f.fights[0].game.spec['parties'][1][0])
        # Solo play with the companion in another zone, or away training in chapter three: you
        # fight alone and the wild partner is not stronger.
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
                self.assertGreater(f.wild[self.ident]['down'], f.now)
            # Right after a battle another one together is possible.
            self.play('ok')
            for p in f.players:
                p['pos'] = f.wild[self.ident-1]['pos'].copy()
            self.play('challenge', self.ident-1)
            self.assertEqual(f.fights[0].seats, [0, 1], outcome)

    async def running(self, f, match):
        # The battle slot may still be used by a battle of the previous test that is closing, and
        # then no process starts in that step: wait until it is free.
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
        # does not hurt, so the battle is won for certain
        match.spec['parties'][1][0].update(health=3, strength=.2)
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
        # The companion's AI raises the shield when below half health and targeted
        # (tactics.shield_hp_threshold). With an opponent who cannot be beaten and a player who
        # falls first, she always gets below half, with several hits of room to play the card.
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
            mon['health'] = 100  # damage is not capped by the remaining health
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
        # Wild battles used to ignore the attack factor: made a hundred times stronger, the first
        # hit has to hurt clearly more.
        weak, strong = await self.first_hit(1), await self.first_hit(100)
        self.assertGreater(weak, 0)
        self.assertGreater(strong, weak*10)


if __name__ == '__main__':
    unittest.main()
