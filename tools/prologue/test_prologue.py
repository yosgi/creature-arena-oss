"""Offline story tests and a two-mode integration test against the project's real Godot sim."""
import unittest
import math

from session import Adventure
from story import PLACES, STORY, land


def stage(kind):
    return next(i for i,s in enumerate(STORY) if s['kind']==kind)


class StoryTest(unittest.TestCase):
    def setUp(self):
        self.g=Adventure()

    def play(self,i,action,value=None):
        self.g.act(i,dict(action=action,value=value,rev=self.g.revision))

    def test_all_paths_and_two_confirmations(self):
        for i,p in enumerate(self.g.players): p.update(owned=[i],team=[i],partner=i)
        for index,scene in enumerate(STORY):
            if scene['kind'] not in ('walk','split'): continue
            self.g.go(index)
            for i in range(2):
                self.play(i,'move','goal')
            for _ in range(175):
                self.g.tick(.075)
                for p in self.g.players:
                    self.assertTrue(land(*p['pos']))
            for i,p in enumerate(self.g.players):
                self.assertLess(math.dist(p['pos'],PLACES[self.g.goal(i)][:2]),20)
            self.play(0,'ok')
            self.play(0,'ok')
            self.assertEqual(index,self.g.index)
            self.play(1,'ok')
            self.assertEqual(index+1,self.g.index)

    def test_same_partner_stale_input_and_private_ballots(self):
        self.g.go(stage('pick'))
        rev=self.g.revision
        for i in range(2): self.play(i,'ok',[1])
        self.assertEqual([p['partner'] for p in self.g.players],[1,1])
        self.g.act(0,dict(action='ok',rev=rev))
        self.assertFalse(self.g.ready[0])
        self.g.go(stage('vote'))
        self.play(1,'ok',0)
        self.assertEqual(self.g.view(0)['motto'],[])
        self.play(0,'ok',1)
        self.assertEqual(self.g.motto,[1,0])

    def test_one_starter_then_optional_recruits(self):
        g=self.g
        g.go(stage('pick'))
        for val in ([1,2], [], [True], [-1], [18], '1', 0):
            self.play(0,'ok',val)
            self.assertFalse(g.ready[0])
        self.play(0,'ok',[16])
        self.assertEqual(g.players[0]['owned'],[])
        self.assertIsNone(g.view(1)['scene']['pending'])
        self.assertEqual(g.view(0)['scene']['pending'],[16])
        self.play(0,'cancel')
        self.play(0,'ok',[12])
        self.play(1,'ok',[13])
        g.go(stage('duel'))
        self.assertEqual(g.fight.spec['picks'],[['ralts'],['gastly']])
        g.go(stage('recruit'))
        for val in ([13], [12,12], [12,0,1,2], [12,99]):
            self.play(0,'ok',val)
            self.assertFalse(g.ready[0])
        self.play(0,'ok',[12,8,17])
        self.play(1,'ok',[13])
        self.play(0,'lead',13)
        self.assertEqual(g.players[0]['partner'],12)
        self.play(0,'lead',17)
        g.go(stage('rescue'))
        self.assertEqual(g.fight.spec['picks'],[['larvitar','ralts','treecko'],['gastly']])
        g.players[0]['team']=[13]
        with self.assertRaises(ValueError):
            g.go(stage('rescue'))

    def test_two_people_have_the_same_pace(self):
        self.g.go(stage('walk'))
        for i in (0,1):
            self.play(i,'move',[self.g.players[i]['pos'][0]+96,190])
        self.g.tick(.075)
        for i,p in enumerate(self.g.players):
            self.assertAlmostEqual(p['pos'][0]-(330+32*i),.075*60)

    def test_passing_does_not_change_either_path(self):
        self.g.go(stage('walk'))
        for i in range(2):
            self.play(i,'move',[394-i*96,190])
        for _ in range(20):
            self.g.tick(.075)
            self.assertEqual([p['pos'][1] for p in self.g.players],[190,190])
        self.assertEqual([p['pos'] for p in self.g.players],[[394,190],[298,190]])
        self.play(0,'move','friend')
        for _ in range(32): self.g.tick(.075)
        self.assertEqual(self.g.players[1]['pos'],[298,190])
        self.assertEqual(self.g.players[0]['pos'],[328,190])
        self.g.players[0]['pos']=[212,154]
        self.play(0,'ok')
        self.assertEqual(self.g.players[0]['pos'],[212,154])

    def test_steering_slides_stops_and_expires(self):
        self.g.go(stage('walk'))
        p=self.g.players[0]
        p['pos']=[234,90]
        self.play(0,'axis',[-1,1])
        for _ in range(10): self.g.tick(.075)
        self.assertTrue(233<p['pos'][0]<=234)
        self.assertGreater(p['pos'][1],100)
        self.assertFalse(self.g.tick(.075))
        self.play(0,'move','goal')
        self.play(0,'axis',[0,0])
        self.assertFalse(self.g.tick(.075))
        before=p['pos']
        self.play(0,'move',[184,100])
        self.g.tick(.075)
        self.assertEqual(before,p['pos'])

    def test_relay_requires_both_players(self):
        self.g.go(stage('signal'))
        for turn in range(6):
            i=turn%2
            color=self.g.view(i)['scene']['color']
            self.assertNotIn('color',self.g.view(1-i)['scene'])
            self.play(1-i,'lamp',color)
            self.play(i,'lamp',color)
            self.play(1-i,'lamp',(color+1)%3)
            self.assertEqual(self.g.signal,turn)
            self.play(1-i,'lamp',color)
        self.assertEqual(self.g.kind,'talk')


class EngineTest(unittest.IsolatedAsyncioTestCase):
    async def test_retry_keeps_the_team_and_shows_only_the_setback(self):
        for reason, text in [('B', '先退回岸边'), ('error', '对战连接中断')]:
            game = Adventure()
            for i, trainer in enumerate(game.players):
                trainer.update(owned=[i], team=[i], partner=i)
            game.go(stage('rescue'))
            game.fight.winner = reason
            game.fight.over = 3.5
            await game.advance_match()
            self.assertEqual(game.view(0)['scene'], dict(kind='retry', text=text))
            game.act(0, dict(rev=game.revision, action='ok'))
            self.assertEqual(game.kind, 'retry')
            game.act(1, dict(rev=game.revision, action='ok'))
            self.assertEqual(game.kind, 'rescue')
            self.assertEqual([p['team'] for p in game.players], [[0], [1]])

    async def test_every_family_matches_the_lab_and_bench(self):
        from roster import PARTNERS
        for base in range(0,len(PARTNERS),6):
            g=Adventure()
            for i,p in enumerate(g.players):
                team=list(range(base+i*3,base+i*3+3))
                p.update(owned=team,team=team,partner=team[0])
            g.go(stage('rescue'))
            match=g.fight
            try:
                for i in range(2): match.action(i,'load',None)
                await g.advance_match()
                for i,p in enumerate(g.players):
                    frame=match.frame(i)
                    state=frame['state']
                    forms=[state['units'][frame['side']+'_'+str(j)]['form'] for j in range(3)]
                    self.assertEqual(forms,[PARTNERS[k]['id'] for k in p['team']])
            finally:
                proc=match.process
                match.close()
                if proc: await proc.wait()

    async def test_referee(self):
        for kind in ('duel','rescue'):
            g=Adventure()
            for i in range(2):g.players[i].update(owned=[i],team=[i],partner=i)
            g.go(stage(kind))
            match=g.fight
            try:
                match.action(0,'load',None)
                await g.advance_match()
                self.assertIsNone(match.process)
                match.action(1,'load',None)
                await g.advance_match()
                for i in range(2):
                    frame=match.frame(i)
                    self.assertEqual(frame['state']['mode'],'1v1' if kind=='duel' else '2v2')
                    self.assertTrue(all(c['card_id'].startswith(frame['side']) for c in frame['state']['hand']))
                    self.assertEqual(frame['state']['units'][frame['side']+'_0']['form'],['charmander','squirtle'][i])
                    self.assertNotIn(frame['side']+'_1',frame['state']['units'])
                    match.action(i,'mount',match.id)
                for _ in range(76):await g.advance_match()
                side=match.frame(0)['side']
                for kind in ('swap','partner'):
                    match.action(0,'card',dict(card_id=side+'_'+kind,target=dict(unit_id=side+'_1')))
                    await g.advance_match()
                    self.assertTrue(any(e['type']=='card_rejected' for e in match.frame(0)['events']))
                match.action(0,'card',dict(card_id=side+'_evolve',target={}))
                await g.advance_match()
                self.assertTrue(any(e.get('reason')=='level_locked' for e in match.frame(0)['events']))
                self.assertEqual(match.frame(0)['state']['battle_report']['seats'][side]['cards'],0)
                self.assertNotIn('evolve',[c['kind'] for c in match.frame(0)['state']['hand']])
                g.books[0].earn([0],40)
                await g.advance_match()
                self.assertIn('evolve',[c['kind'] for c in match.frame(0)['state']['hand']])
                match.action(0,'card',dict(card_id=side+'_evolve',target={}))
                for _ in range(28):await g.advance_match()
                self.assertNotIn('evolve',[c['kind'] for c in match.frame(0)['state']['hand']])
                self.assertEqual(match.frame(0)['state']['units'][side+'_0']['evolution_stage'],2)
                self.assertNotIn('evolve',[c['kind'] for c in match.frame(1)['state']['hand']])
                frame=match.frame(0)['state']
                self.assertGreater(frame['tick'],30)
                self.assertGreaterEqual(frame['battle_report']['seats'][side]['cards'],1)
                match.meta['loaded'][1]=False
                await g.advance_match()
                self.assertEqual(frame['tick'],match.frame(0)['state']['tick'])
            finally:
                proc=match.process
                match.close()
                if proc: await proc.wait()


if __name__=='__main__':
    unittest.main()
