"""Field encounters, independent seats and real Godot lineup checks."""
import json
import os
import subprocess
import unittest

from battle.bridge import PROJECT
from battle.encounter import member, reward
from creatures.field_data import FAMILY, FORMS, LINES, START_STAGE
from creatures.growth import requirements
from real_battle import started
from rooms.room import Room


class Encounters(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.room = Room()
        game = self.room.game
        for i in range(2):
            game.act(i,dict(rev=game.revision,action='ok',value=dict(name='小'+str(i),look=i)))
        for i in range(2):
            game.choose(i,[i])
        self.field = game.field
        self.field.panel = [None, None]  # the opening is read
        self.ident = max(self.field.wild)-1
        for p in self.field.players:
            p['pos'] = self.field.wild[self.ident]['pos'].copy()  # in reach of it

    def play(self,i,action,value=None):
        g = self.room.game
        g.act(i,dict(rev=g.revision_for(i),action=action,value=value))

    async def asyncTearDown(self):
        self.room.close_matches()

    def test_field_ownership_and_seat_revisions(self):
        game = self.room.game
        rev = game.revision_for(0)
        self.play(1,'challenge',self.ident)
        self.play(0,'throw',self.ident)  # it is in the battle of the other
        self.assertEqual(game.view(1)['scene']['kind'],'wildFight')
        self.assertEqual(game.view(1)['fight']['loaded'],[True,False])
        self.assertEqual(game.view(0)['scene']['kind'],'field')
        self.assertEqual(game.view(0)['rev'],rev)
        self.assertEqual(len(self.field.books[0]),1)
        self.play(0,'axis',[1,0])
        x=game.players[0]['pos'][0]
        game.tick(.075)
        self.assertGreater(game.players[0]['pos'][0],x)
        self.play(0,'challenge',self.ident-1)
        # One battle at a time: the second trainer is asked to help instead (test_friend_first).
        self.assertEqual(self.room.count_matches(),1)
        self.assertEqual(self.field.panel[0][0],'help_friend')
        self.play(1,'load')
        self.assertTrue(all(game.view(1)['fight']['loaded']))

    def test_loss_draw_error_retreat_never_reward(self):
        f=self.field
        for outcome in ('loss','draw','error','retreat'):
            self.play(0,'challenge',self.ident)
            self.assertNotIn(self.ident,f.wild)
            f.finish(0,outcome)
            self.assertEqual(f.books[0][0]['xp'],0)
            self.assertIn(self.ident,f.wild)
            self.play(0,'ok')
        self.assertFalse(f.respawn)

    def test_each_individual_grows_once(self):
        f=self.field
        f.books[0].extend([member('pichu',5,4),member('pichu',5,4)])
        self.play(0,'lead',1)
        self.play(0,'challenge',self.ident)
        self.play(0,'lead',2)
        f.finish(0,'victory')
        xp=f.books[0][1]['xp']
        self.assertEqual(f.players[0]['lead'],'pikachu')
        self.assertGreater(xp,f.books[0][2]['xp'])
        # Number 0 is in the team but did not fight: it gets half the experience, not none.
        bench=f.books[0][0]['xp']
        self.assertGreater(bench,0)
        self.assertEqual([(r['slot'],r['fought']) for r in f.results[0]['growth']],[(1,True),(0,False)])
        f.finish(0,'victory')
        self.assertEqual(f.books[0][0]['xp'],bench)
        # The loser stays lying there and is not replaced at once; a second finish does nothing.
        self.assertFalse(f.respawn)
        self.assertEqual(f.wild[self.ident]['down_by'],0)
        self.assertEqual(f.books[0][1]['xp'],xp)
        self.play(0,'ok')
        f.players[0]['pos']=f.wild[self.ident-1]['pos'].copy()
        self.play(0,'challenge',self.ident-1)
        self.assertEqual(f.fights[0].game.spec['field'][0]['stage'],2)

    def test_entire_level_curve_and_all_forms(self):
        target=dict(key='mareep',level=8,rank=1)
        for key,line in LINES.items():
            mon=member(key,1,9)
            for _ in range(40):
                after=reward(mon,target,line)
                self.assertTrue(mon['level']<=after['level']<=mon['level']+1)
                # The form follows the family's requirements (5/10 for the first families; for
                # newer ones see progression.json).
                stage=sum(n<=after['level'] for n in requirements(key))
                if key == 'eevee' and stage:
                    self.assertIn(after['form'], ('vaporeon','jolteon','flareon','espeon','umbreon'))
                    if mon['form'] != 'eevee': self.assertEqual(after['form'], mon['form'])
                else:
                    self.assertEqual(after['form'],line[min(stage,len(line)-1)])
                mon=after
            self.assertEqual(mon['level'],10)
            self.assertIsNone(mon['next'])
            self.assertEqual(mon,reward(mon,target,line))

    def test_no_capture_inside_battle(self):
        # No balls during a battle: capture and continue are ignored, no ball is spent, and no
        # rate is shown.
        f=self.field
        self.play(1,'challenge',self.ident)
        fight=f.fights[1]
        self.play(1,'capture',100)
        self.play(1,'continue')
        self.assertEqual(f.life.bags[1]['balls'],10)
        scene=f.view(1)
        self.assertNotIn('rate',scene)
        self.assertFalse(fight.retreating)
        self.play(1,'retreat')
        self.assertTrue(fight.retreating)

    async def test_real_referee_accepts_high_level_partner(self):
        # From level 15 on the attribute factor exceeds the seat bonus cap of 1.25; a wild battle
        # must still start.
        f=self.field
        mon=member('charmander',20,9)
        f.books[1].append(dict(mon,form='charizard'))
        self.play(1,'lead',1)
        self.play(1,'challenge',self.ident)
        match,seat=self.room.match(1)
        self.assertGreater(match.spec['field'][0]['mult'],1.25)
        self.play(1,'load')
        await started(self,f,1,match)
        frame=match.frame(seat)
        self.assertIsNotNone(frame)
        # Someone fighting alone has a hand too: cards and energy are drawn beside the enlarged
        # battlefield (web/shared-hand.js).
        self.assertEqual('player_0',frame['controls']['active'])
        self.assertTrue(frame['controls']['cards'])
        unit=frame['state']['units']['player_0']
        self.assertEqual(unit['evolution_stage'],3)
        self.play(1,'retreat')
        await f.advance(1)

    async def test_real_referee_and_evolved_partner(self):
        f=self.field
        mon=member('charmander',10,9)
        f.books[1].append(dict(mon,form='charizard'))
        self.play(1,'lead',1)
        self.play(1,'challenge',self.ident)
        match,seat=self.room.match(1)
        self.play(1,'load')
        await started(self,f,1,match)
        frame=match.frame(seat)
        unit=frame['state']['units']['player_0']
        self.assertEqual(unit['evolution_stage'],3)
        self.assertFalse(any(c['kind']=='evolve' for c in frame['state']['hand']))
        self.play(1,'mount',match.id)
        for _ in range(1000):
            await f.advance(1)
            if f.fights[1].health()<.9 or match.winner:break
        self.assertLess(f.fights[1].health(),.9)
        proc=match.process
        self.play(1,'retreat')
        await f.advance(1)
        await proc.wait()
        self.assertIsNone(match.process)
        self.assertIn(self.ident,f.wild)

    def test_adventure_final_forms_get_manual_and_enemy_signatures(self):
        spec = dict(coop=False, opponents=[], picks=[['charmander'], ['squirtle']], solo=True,
                    gates=[[0, 0], [0, 0]], retry_balls=0,
                    parties=[[dict(family=key, stage=3, level=10, mult=1, health=6, strength=.2)]
                             for key in ('charmander', 'squirtle')])
        proc = subprocess.Popen([os.environ.get('PROLOGUE_GODOT','godot'), '--headless',
                                 '--path', str(PROJECT), '-s', 'adventure/battle/referee.gd'],
                                stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                stderr=subprocess.DEVNULL, text=True)
        manual = enemy = False
        cards = []
        try:
            proc.stdin.write(json.dumps(spec)+'\n')
            for n in range(1000):
                proc.stdin.write(json.dumps(dict(cards=cards, assist=[False,False], delta=.075 if n else 0))+'\n')
                proc.stdin.flush()
                cards = []
                while True:
                    raw = proc.stdout.readline()
                    self.assertTrue(raw, 'referee exited')
                    if raw.startswith('@battle'): break
                reply = json.loads(raw[7:])
                player, foe = reply['packets']
                for frame in (player, foe):
                    unit = frame['state']['units'][frame['state']['active'][frame['side']]]
                    if not n:
                        self.assertEqual(3, unit['evolution_stage'])
                        self.assertTrue(any(c['kind']=='signature' and c['unit_id']==unit['id']
                                            for c in frame['state']['hand']))
                own = player['state']['units']['player_0']
                opponent = player['state']['units']['opponent_0']
                for event in player['events'] + foe['events']:
                    if event.get('type')=='card_played' and event.get('kind')=='signature':
                        manual |= event.get('side')=='player' and not event.get('auto',False)
                        enemy |= event.get('side')=='opponent'
                if manual and enemy: break
                if reply['winner']: break
                if not manual and own['signature_charge'] >= 1 and own['state'] not in ('entering','channeling'):
                    card = next(c for c in player['state']['hand'] if c['kind']=='signature')
                    cards=[dict(seat=0,card=dict(card_id=card['card_id'],target=dict(point=opponent['position'])))]
            self.assertTrue(manual, 'player can manually cast the charged signature')
            self.assertTrue(enemy, 'opponent automatically uses a signature')
        finally:
            proc.stdin.close()
            proc.wait(30)
            proc.stdout.close()

    def referee_cards(self, spec):
        """Run one whole referee match and list what the opponent seat played or got shielded by."""
        proc=subprocess.Popen([os.environ.get('PROLOGUE_GODOT','godot'),'--headless','--path',str(PROJECT),
                               '-s','adventure/battle/referee.gd'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL,text=True)
        cards,shields,winner=[],[],''
        try:
            proc.stdin.write(json.dumps(spec)+'\n')
            for n in range(6000):
                # The trainer seat fights on assist, so both sides keep the pressure on.
                proc.stdin.write(json.dumps(dict(cards=[],assist=[True,False],delta=.075 if n else 0))+'\n')
                proc.stdin.flush()
                while True:
                    raw=proc.stdout.readline()
                    self.assertTrue(raw,'referee exited')
                    if raw.startswith('@battle'):break
                reply=json.loads(raw[7:])
                for e in reply['packets'][1]['events']:
                    if e.get('side')!='opponent':continue
                    if e['type']=='card_played':cards.append(e['kind'])
                    if e['type']=='shield_applied':shields.append(e.get('move_id',''))
                winner=reply['winner']
                if winner:break
        finally:
            proc.stdin.close()
            proc.wait(30)
            proc.stdout.close()
        self.assertIn(winner,('A','B','draw'))
        return cards,shields

    def test_wild_side_plays_no_trainer_cards(self):
        # Wild partners have no trainer, so they never play shield, evolution, partner or switch
        # cards.
        self.play(1,'challenge',self.ident)
        match,_=self.room.match(1)
        spec=json.loads(json.dumps(match.spec))
        self.room.close_matches()
        self.assertIn('field',spec)
        cards,shields=self.referee_cards(spec)
        self.assertEqual(cards,[])
        # A shield from the creature's own move would carry its move_id; a card shield has none.
        self.assertNotIn('',shields)
        # The same lineup as a trainer fight (no field entry) still plays its hand as before.
        # Always against Meowth: a Ditto may win before its trainer needs a shield.
        self.assertEqual(spec['picks'][1],[spec.pop('field')[1]['family']])
        spec['picks'][1]=['meowth']
        cards,shields=self.referee_cards(spec)
        self.assertIn('shield',cards)
        self.assertIn('',shields)

    def test_all_lineups_in_godot(self):
        data = [dict(family=FAMILY[key],stage=START_STAGE[key]+i,form=form)
                for key,line in LINES.items() for i,form in enumerate(line)]
        self.assertEqual(len(data),len(FORMS))
        result=subprocess.run([os.environ.get('PROLOGUE_GODOT','godot'),'--headless','--path',str(PROJECT),
                               '-s','adventure/tools/verify_field_forms.gd'],
                               input=json.dumps(data)+'\n',text=True,capture_output=True,timeout=60)
        self.assertIn('@forms[]',result.stdout,(result.stderr[-500:],result.stdout[-900:]))
        self.assertEqual(result.returncode,0)


if __name__=='__main__':
    unittest.main()
