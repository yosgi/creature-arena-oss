"""Offline story tests and a two-mode integration test against the project's real Godot sim."""
import unittest
import math

from session import Adventure, TRACK
from roster import PARTNERS
from story import CHAPTER_ONE, CHAPTER_TWO, CUES, PLACES, STORY, land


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

    def test_partner_dialogue_matches_both_actual_picks(self):
        pose=next(i for i,s in enumerate(STORY) if s.get('text')=='{pose}')
        challenge=next(i for i,s in enumerate(STORY) if s.get('text')=='{challenge}')
        for i,a in enumerate(PARTNERS):
            for j,b in enumerate(PARTNERS):
                g=Adventure()
                g.go(stage('pick'))
                g.choose(0,[i])
                g.choose(1,[j])
                for index,mon,speaker in ((pose,a,1),(challenge,b,0)):
                    g.go(index)
                    self.assertIn(mon['name'],g.scene['text'])
                    self.assertEqual(g.scene['speaker'],speaker)
                    self.assertEqual(g.view(0)['scene'],g.view(1)['scene'])
                self.assertEqual('两只' in g.scene['text'],i==j)

    def test_dialogue_roles_follow_duel_and_private_notes(self):
        for winner in (-1,0,1):
            first=0 if winner==0 else 1
            for choices in ((0,0),(0,1),(1,0),(1,1)):
                g=Adventure()
                g.winner=winner
                g.players[0].update(name='阿禾',look=5,partner=1)
                g.players[1].update(name='小海',look=7,partner=8)
                g.go(stage('ticket'))
                for seat in (1,0):
                    g.act(seat,dict(action='ok',rev=g.revision,value=choices[seat]))
                self.assertEqual(g.scene['speaker'],g.players[1-first]['look'])
                self.assertEqual(g.scene['who'],g.players[1-first]['name'])
                self.assertEqual('偷看' in g.scene['text'],choices[0]==choices[1])
                if choices[0]!=choices[1]:
                    self.assertIn(('后天','比一场')[choices[first]],g.scene['text'])
                for n,s in enumerate(STORY):
                    if s['kind']!='talk': continue
                    g.go(n)
                    self.assertNotRegex(g.scene['who'] + g.scene['text'], r'[{}]')
                    if n==CUES['knock']:
                        self.assertIn('小海',g.scene['text'])
                    if s['who']=='{W}':
                        self.assertEqual(g.scene['speaker'],g.players[first]['look'])

    def test_separate_evidence_and_both_decisions(self):
        for choices in ((0,0),(1,0),(0,1),(1,1)):
            g=Adventure()
            g.go(stage('pick'))
            for seat in (0,1):
                g.choose(seat, [10 if seat==0 else 5])
            g.go(stage('search'))
            self.assertEqual([g.goal(i) for i in range(2)],['bench','depot'])
            g.go(stage('inspect'))
            self.assertNotEqual(g.view(0)['scene']['options'],g.view(1)['scene']['options'])
            for n in (True,-1,2,'1',{}):
                g.act(0,dict(action='ok',rev=g.revision,value=n))
                self.assertFalse(g.ready[0])
            for i in (0,1):
                g.act(i,dict(action='ok',rev=g.revision,value=choices[i]))
                if not i:
                    self.assertIsNone(g.view(1)['scene']['pending'])
                    self.assertNotIn('found',g.view(1)['scene'])
            self.assertEqual(g.kind,'evidence')
            self.assertIn('柿子巷',g.view(0)['scene']['text'])
            self.assertNotIn('七号',g.view(0)['scene']['text'])
            self.assertIn('七号',g.view(1)['scene']['text'])
            self.assertNotIn('柿子巷',g.view(1)['scene']['text'])
            g.go(stage('homeChoice'))
            rev=g.revision
            g.act(1,dict(rev=rev,action='ok',value=choices[1]))
            self.assertEqual(g.view(0)['decisions'],[])
            self.assertIsNone(g.view(0)['scene']['pending'])
            for _ in range(2):
                g.act(0,dict(rev=rev,action='ok',value=choices[0]))
            self.assertEqual(g.decisions,list(choices))
            self.assertNotIn(g.pet,[10,5])
            self.assertEqual(g.keeper,choices.index(0) if 0 in choices else None)
            for i,p in enumerate(g.players):
                self.assertEqual(p['owned'].count(g.pet),int(i==g.keeper))
                self.assertEqual(p['team'],[p['partner']])
                self.assertEqual(g.pet in g.books[i].records,i==g.keeper)
                if i==g.keeper:
                    self.assertEqual(g.books[i].records[g.pet]['xp'],0)

    def test_station_preserves_first_duel_and_partner_levels(self):
        g=self.g
        g.go(stage('pick'))
        for i in range(2):
            g.choose(i,[i])
            g.books[i].earn([i],135)
        g.winner=1
        g.go(stage('tickets'))
        self.play(0,'ok')
        self.assertEqual(g.kind,'tickets')
        self.play(1,'ok')
        self.assertEqual(g.index,CHAPTER_TWO)
        self.assertEqual(g.winner,1)
        for kind in ('post','orchardBattle'):
            g.go(stage(kind))
            self.assertTrue(g.fight.spec['coop'])
            self.assertEqual(g.fight.spec['gates'][:2],[[0,10],[0,10]])
            self.assertEqual(g.fight.spec['picks'],[['charmander'],['squirtle']])
        self.assertEqual(g.winner,1)

    def test_station_preview_and_solo_route(self):
        for choice in (0,1):
            g=Adventure()
            g.preview=g.station_preview=True
            g.start_solo(g.revision,dict(name='海',look=1))
            g.choose(0,[1])
            self.assertEqual(g.index,CHAPTER_TWO)
            self.assertEqual(g.books[0].records[1]['level'],1)
            g.go(stage('homeChoice'))
            g.act(0,dict(action='ok',rev=g.revision,value=choice))
            self.assertEqual(g.keeper,None if choice else 0)

    def test_lighthouse_and_station_are_different_stories(self):
        before=''.join(s.get('text','') for s in STORY[:CHAPTER_ONE])
        self.assertIn('十年',before)
        self.assertIn('谁先成为冠军',before)
        self.assertNotIn('白川',before)
        self.assertNotIn('三年',before)
        self.assertLess(stage('duel'),stage('photo'))
        self.assertLess(CUES['hatch'],stage('gym'))
        self.assertLess(stage('letter'),CUES['lastCall'])
        self.assertLess(CUES['lastGone'],stage('homeChoice'))

    def test_same_single_starter_for_duel_and_rescue(self):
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
        self.assertNotIn('recruit', [s['kind'] for s in STORY])
        g.go(stage('rescue')-1)
        self.assertEqual(g.goal(0), 'pier')
        g.choose(0,[17])
        self.play(0,'lead',17)
        g.go(stage('rescue'))
        self.assertEqual(g.fight.spec['picks'],[['ralts'],['gastly']])
        g.players[0].update(team=[12,17],owned=[12,17])
        with self.assertRaises(ValueError):
            g.go(stage('rescue'))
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

    def test_chair_and_photos_follow_the_rescue(self):
        g=self.g
        g.go(stage('photo'))
        self.assertTrue(g.view(0)['berry'])
        self.assertFalse(g.view(0)['shared'])
        self.assertFalse(g.view(0)['marill'])
        g.go(stage('signal')+1)
        self.assertTrue(g.view(0)['lit'])
        self.assertTrue(g.view(0)['storm'])
        g.go(stage('rescue')+2)
        self.assertTrue(g.view(0)['atPier'])
        note=max(i for i,s in enumerate(STORY) if s['kind']=='vote')
        for votes in ([0,0],[1,1],[0,1]):
            g.motto=votes
            g.go(note-1)
            self.assertTrue(g.view(0)['sheltered'])
            self.assertTrue(g.view(0)['shared'])
            self.assertFalse(g.view(0)['atPier'])
            self.assertFalse(g.view(0)['berry'])
            self.assertIn('椅子',g.scene['text'])
        g.go(note+1)
        self.assertTrue(g.view(0)['departure'])
        self.assertFalse(g.view(0)['sheltered'])

    def test_two_tickets_and_continuity(self):
        g=self.g
        g.go(stage('pick'))
        for i in range(2):
            g.players[i].update(name=['林','月'][i],look=i)
            self.play(i,'ok',[i])
            g.books[i].earn([i],[236,560][i])
        g.winner=0
        g.go(stage('postcard'))
        self.play(1,'ok')
        self.assertFalse(g.view(1).get('maple'))
        self.play(0,'ok')
        self.assertEqual(g.index,CHAPTER_ONE)
        for i in range(2):
            self.assertEqual(g.view(i)['journal'][i]['level'],[7,10][i])
            self.assertEqual(g.players[i]['owned'],[i])
        g.go(next(i for i,s in enumerate(STORY) if s.get('who')=='{W}'))
        self.assertEqual(g.scene['who'],'林')
        g.go(stage('ticket'))
        self.play(0,'ok',-1)
        self.assertFalse(g.ready[0])
        self.play(0,'ok',0)
        self.assertIsNone(g.view(1)['scene']['pending'])
        self.assertEqual(g.view(1)['tickets'],[])
        self.play(1,'ok',1)
        self.assertEqual(g.view(0)['tickets'],STORY[stage('ticket')]['options'])
        self.assertEqual(g.scene['cue'],'exchange')

    def test_track_ownership_concurrent_turns_and_ack(self):
        g=self.g
        g.go(stage('rails'))
        before=g.view(0)['scene']['track']
        self.play(0,'ok')
        rev=g.revision
        for invalid in (None, True, {}, dict(tile=2,angle=before[2]),dict(tile=-1,angle=1)):
            self.play(0,'turn',invalid)
        self.assertEqual(g.track,before)
        for i in (0,1):
            msg=dict(action='turn',rev=rev,value=dict(tile=i*2,angle=before[i*2]))
            g.act(i,msg)
            g.act(i,msg)
            self.assertEqual(g.track[i*2],(before[i*2]+1)%4)
        for tile in range(8):
            for _ in range(3):
                if g.track[tile]!=TRACK[tile]:
                    self.play(tile%4//2,'turn',dict(tile=tile,angle=g.track[tile]))
        self.assertTrue(g.view(1)['scene']['connected'])
        self.play(0,'ok')
        self.assertEqual(g.kind,'rails')
        self.play(1,'ok')
        self.assertTrue(g.view(0)['green'])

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
            self.assertEqual(game.view(0)['outcome'] is None, reason=='error')
            game.act(0, dict(rev=game.revision, action='ok'))
            self.assertEqual(game.kind, 'retry')
            game.act(1, dict(rev=game.revision, action='ok'))
            self.assertEqual(game.kind, 'rescue')
            self.assertEqual([p['team'] for p in game.players], [[0], [1]])
            self.assertEqual(game.fight.spec['retry_balls'], 1 if reason=='B' else 0)

    async def test_station_battles_keep_real_results_and_do_not_block_the_letter(self):
        for kind in ('post','orchardBattle'):
            for winner in ('B','draw','A','error'):
                game=Adventure()
                game.go(stage('pick'))
                game.choose(0,[0])
                game.choose(1,[1])
                game.winner=1
                game.go(stage(kind))
                game.fight.winner,game.fight.over=winner,3.5
                await game.advance_match()
                if winner=='error':
                    self.assertEqual(game.kind,'retry')
                    self.assertNotIn(kind,game.record)
                    continue
                self.assertEqual(game.kind,'result')
                self.assertEqual(game.view(0)['scene']['winner'],winner)
                self.assertEqual(game.winner,1)
                self.assertEqual(game.record[kind],winner)
                self.assertEqual(game.view(0)['outcome']['gained']>0,winner=='A')
                for seat in (0,1):
                    game.act(seat,dict(rev=game.revision,action='ok'))
                self.assertEqual(game.kind,'talk')
                self.assertNotIn('{',game.scene['text'])

    async def test_rescue_retry_balls_only_for_the_original_trainers(self):
        for losses in (0, 1, 3):
            g=Adventure()
            g.go(stage('pick'))
            g.choose(0,[17])
            g.choose(1,[0])
            g.rescue_losses=losses
            g.go(stage('rescue'))
            battle=g.fight
            try:
                for i in range(2): battle.action(i,'load',None)
                await g.advance_match()
                sides=battle.frame(0)['state']['sides']
                for side in ('a1','a2'):
                    self.assertEqual(sides[side]['pokeballs'], 2+min(losses,2))
                for side in ('b1','b2'):
                    self.assertEqual(sides[side]['pokeballs'], 2)
                self.assertEqual(g.books[0].records[17]['xp'], 0)
            finally:
                proc=battle.process
                battle.close()
                if proc: await proc.wait()

    async def test_every_family_matches_the_lab(self):
        from roster import PARTNERS
        for base in range(0,len(PARTNERS),2):
            g=Adventure()
            for i,p in enumerate(g.players):
                team=[base+i]
                p.update(owned=team,team=team,partner=team[0])
            g.go(stage('rescue'))
            match=g.fight
            try:
                for i in range(2): match.action(i,'load',None)
                await g.advance_match()
                for i,p in enumerate(g.players):
                    frame=match.frame(i)
                    state=frame['state']
                    self.assertEqual(state['units'][frame['side']+'_0']['form'],PARTNERS[p['partner']]['id'])
                    self.assertNotIn(frame['side']+'_1', state['units'])
                    self.assertNotIn('evolve', [card['kind'] for card in state['hand']])
            finally:
                proc=match.process
                match.close()
                if proc: await proc.wait()

    async def test_gym_has_its_own_opponents_and_retries(self):
        g=Adventure()
        g.preview=True
        g.start_solo(g.revision,dict(name='林',look=2))
        self.assertEqual(g.kind,'pick')
        g.choose(0,[10])
        self.assertEqual(g.index,CHAPTER_ONE)
        self.assertEqual(g.view(0)['journal'][10]['level'],1)
        g.rescue_losses=3
        g.go(stage('gym'))
        battle=g.fight
        self.assertEqual(battle.spec['retry_balls'],0)
        try:
            battle.action(0,'load',None)
            await g.advance_match()
            units=battle.frame(0)['state']['units']
            self.assertEqual([units[s+'_0']['form'] for s in ('b1','b2')],['growlithe','mareep'])
        finally:
            proc=battle.process
            battle.close()
            if proc: await proc.wait()
        battle.winner,battle.over='B',3.5
        await g.advance_match()
        self.assertEqual(g.kind,'retry')
        self.assertEqual(g.gym_losses,1)
        g.act(0,dict(rev=g.revision,action='ok'))
        self.assertEqual(g.kind,'gym')
        self.assertEqual(g.fight.spec['retry_balls'],1)
        g.fight.winner,g.fight.over='A',3.5
        await g.advance_match()
        self.assertEqual(g.scene,dict(kind='result',battle='gym'))

    async def test_evolution_gate_is_frozen_until_next_battle(self):
        for xp,can_first,can_second in ((134,False,False),(135,True,False),(559,True,False),(560,True,True)):
            g=Adventure()
            g.go(stage('pick'))
            g.choose(0,[0])
            g.choose(1,[1])
            g.books[0].earn([0],xp)
            g.go(stage('duel'))
            match=g.fight
            try:
                for i in range(2): match.action(i,'load',None)
                await g.advance_match()
                for i in range(2): match.action(i,'mount',match.id)
                g.books[0].earn([0],560)  # Even a later record change cannot unlock this match.
                for _ in range(68): await g.advance_match()
                def offered(i):
                    return any(c['kind']=='evolve' for c in match.frame(i)['state']['hand'])
                self.assertEqual(offered(0),can_first)
                self.assertFalse(offered(1))
                match.action(0,'card',dict(card_id='player_evolve',target={}))
                for _ in range(28):await g.advance_match()
                self.assertEqual(match.frame(0)['state']['units']['player_0']['evolution_stage'],2 if can_first else 1)
                self.assertEqual(offered(0),can_second)
            finally:
                proc=match.process
                match.close()
                if proc:await proc.wait()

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
                self.assertEqual(g.books[0].records[0]['level'],1)
                for _ in range(110):
                    await g.advance_match()
                self.assertGreater(match.frame(0)['state']['elapsed'],10)
                match.action(0,'card',dict(card_id=side+'_evolve',target={}))
                await g.advance_match()
                self.assertTrue(any(e.get('reason')=='level_locked' for e in match.frame(0)['events']))
                self.assertEqual(g.books[0].records[0]['xp'],0)
                self.assertNotIn('evolve',[c['kind'] for c in match.frame(0)['state']['hand']])
                self.assertEqual(match.frame(0)['state']['units'][side+'_0']['evolution_stage'],1)
                frame=match.frame(0)['state']
                self.assertGreater(frame['tick'],30)
                self.assertEqual(frame['battle_report']['seats'][side]['cards'],0)
                match.meta['loaded'][1]=False
                await g.advance_match()
                self.assertEqual(frame['tick'],match.frame(0)['state']['tick'])
            finally:
                proc=match.process
                match.close()
                if proc: await proc.wait()


if __name__=='__main__':
    unittest.main()
