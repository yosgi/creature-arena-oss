"""Run with python3 -m unittest -v test_solo.py."""
import unittest

from rooms import Room
from growth import thresholds
from story import STORY, stage, land
import math


class SingleTrainer(unittest.TestCase):
    def setUp(self):
        self.room = Room()
        self.room.tokens[0] = 'owner'
        self.g = self.room.game
        self.profile = dict(name='小岚', look=5)

    def send(self, action, value=None, seat=0):
        self.room.act(seat, dict(action=action, value=value, rev=self.g.revision))

    def test_occupied_seat_is_never_replaced(self):
        self.send('solo', self.profile, seat=1)
        self.assertFalse(self.g.solo)
        self.room.tokens[1] = 'friend'
        self.assertFalse(self.room.can_start_solo())
        self.send('solo', self.profile)
        self.assertFalse(self.g.solo)
        self.assertEqual(self.g.kind, 'lobby')
        self.send('ok', self.profile)
        self.send('ok', dict(name='小林', look=4), seat=1)
        self.assertEqual(self.g.kind, 'talk')
        self.assertFalse(self.g.solo)

    def test_solo_after_ready_preserves_character(self):
        self.send('ok', self.profile)
        self.send('solo')
        self.assertTrue(self.g.solo)
        self.assertEqual(self.g.players[0]['name'], '小岚')
        self.assertEqual(self.g.players[0]['look'], 5)
        self.assertNotEqual(self.g.players[1]['name'], '小岚')
        self.assertFalse(self.room.can_start_solo())

    def test_companion_waits_then_walks_more_slowly(self):
        self.send('solo',self.profile)
        self.g.go(stage('walk'))
        before=[p['pos'][:] for p in self.g.players]
        for _ in range(20): self.g.tick(.075)
        self.assertEqual(before,[p['pos'] for p in self.g.players])
        self.g.act(0,dict(rev=self.g.revision,action='axis',value=[1,0]))
        self.g.tick(.075)
        self.assertAlmostEqual(math.dist(before[0],self.g.players[0]['pos']),60*.075)
        self.assertAlmostEqual(math.dist(before[1],self.g.players[1]['pos']),56*.075)

    def test_split_errand_overlaps_return_walk(self):
        self.send('solo',self.profile)
        self.g.players[0]['pos']=[87,307]
        self.g.players[1]['pos']=[117,307]
        self.g.go(stage('split'))
        def send(action,val=None):
            self.g.act(0,dict(rev=self.g.revision,action=action,value=val))
        send('move','goal')
        for _ in range(42): self.g.tick(.075)
        self.assertFalse(self.g.ready[1])
        tree=self.g.stand_at(1)
        send('ok')
        self.assertEqual(self.g.kind,'talk')
        last=self.g.players[1]['pos']
        for _ in range(20): self.g.tick(.075)
        self.assertNotEqual(last,self.g.players[1]['pos'])
        send('ok')
        self.assertIn(tree,self.g.paths[1])
        send('move','goal')
        passed_tree=False
        for _ in range(175):
            self.g.tick(.075)
            pos=self.g.players[1]['pos']
            self.assertTrue(land(*pos))
            passed_tree |= math.dist(pos,tree)<5
            if self.g.kind!='walk':break
            if not self.g.paths[0] and not self.g.ready[0]:send('ok')
            if self.g.kind!='walk':break
        self.assertTrue(passed_tree)
        self.assertEqual(self.g.kind,'talk')

    def test_all_story_nodes_without_a_second_client(self):
        self.send('solo', self.profile)
        self.assertTrue(self.g.solo)
        for index,scene in enumerate(STORY[1:],1):
            self.assertEqual(self.g.index, index)
            kind = scene['kind']
            def action(key, value=None):
                self.g.act(0, dict(rev=self.g.revision, action=key, value=value))
            if kind in ('walk', 'split','search'):
                action('move', 'goal')
                for _ in range(180):
                    self.g.tick(.075)
                self.assertTrue(self.g.ready[1])
                action('ok')
            elif kind=='pick':
                action('ok', [0])
                self.assertEqual(self.g.players[1]['partner'], 1)
            elif kind in ('vote','ticket','inspect','homeChoice'):
                action('ok', 1)
            elif kind=='signal':
                action('lamp', 1)
                self.assertEqual(self.g.signal,0)
                for turn in range(6):
                    s = self.g.view(0)['scene']
                    self.assertEqual(s['done'],turn)
                    action('lamp',s['color'] if s['role']=='read' else s['lit'][0])
            elif kind=='rails':
                from session import TRACK
                for tile in (0,1,4,5):
                    for _ in range(3):
                        if self.g.track[tile]!=TRACK[tile]: action('turn',dict(tile=tile,angle=self.g.track[tile]))
                self.assertTrue(self.g.view(0)['scene']['connected'])
                action('ok')
            elif kind in ('duel','rescue','gym','post','orchardBattle'):
                self.assertTrue(self.g.fight.spec['solo'])
                self.assertEqual(self.g.fight.spec['picks'],[['charmander'],['squirtle']])
                self.assertEqual(self.g.fight.meta['loaded'], [False,True])
                self.assertEqual(self.g.fight.meta['mounted'], [False,True])
                self.g.go(index+1)
            elif kind=='end':
                self.assertEqual(len(self.g.tickets),2)
                self.assertEqual(len(self.g.notes),2)
            else:
                action('ok')


class SoloBattle(unittest.IsolatedAsyncioTestCase):
    async def test_low_level_allies_and_opponents_stay_in_base_form(self):
        for kind in ('duel','gym'):
            game=Room().game
            game.start_solo(game.revision,dict(name='小林',look=0))
            game.go(stage('pick'))
            game.choose(0,[0])
            game.go(stage(kind))
            battle=game.fight
            try:
                battle.action(0,'load',None)
                await game.advance_match()
                battle.action(0,'mount',battle.id)
                for _ in range(225):
                    await game.advance_match()
                    frame=battle.frame(0)
                    self.assertNotIn('evolve',[c['kind'] for c in frame['state']['hand']])
                    for unit in frame['state']['units'].values():
                        self.assertEqual(unit['evolution_stage'],1)
                    if battle.winner: break
                self.assertGreater(frame['state']['elapsed'],8)
                self.assertEqual(game.view(0)['journal'][0]['level'],1)
            finally:
                proc=battle.process
                battle.close()
                if proc:await proc.wait()

    async def test_godot_controls_the_rival_and_the_ally(self):
        for kind in ('duel','rescue'):
            game = Room().game
            game.start_solo(game.revision, dict(name='小林',look=0))
            for i,trainer in enumerate(game.players):
                trainer.update(owned=[i],team=[i],partner=i)
            # Test the AI with a legal card from the start, independent of when
            # incoming damage happens to be high enough to trigger a shield.
            game.books[1].earn([1],thresholds(1)[4])
            game.go(STORY.index(dict(kind=kind)))
            battle = game.fight
            try:
                battle.action(0,'load',None)
                await game.advance_match()
                battle.action(0,'mount',battle.id)
                for _ in range(210):
                    await game.advance_match()
                    state = battle.frame(0)['state']
                    other = 'a2' if kind=='rescue' else 'opponent'
                    if state['battle_report']['seats'][other]['cards']>0:
                        break
                self.assertGreater(state['battle_report']['seats'][other]['cards'],0)
                self.assertEqual(state['units'][battle.frame(0)['side']+'_0']['evolution_stage'],1)
                self.assertEqual(state['battle_report']['seats'][battle.frame(0)['side']]['cards'],0)
            finally:
                proc = battle.process
                battle.close()
                if proc:
                    await proc.wait()
