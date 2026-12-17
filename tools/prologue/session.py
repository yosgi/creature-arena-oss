import math
from wild import Field
from bridge import Match
from growth import Collection, describe, experience, evolution_gates, ENCOUNTERS
from story import CHAPTER_ONE, CHAPTER_TWO, SEARCH, STORY, stage, SETTINGS, PLACES, land, path, dialogue
from roster import PARTNERS, valid, battle_team

WALK_SPEED = 60  # world pixels per second, for both humans
COMPANION_SPEED = 56
FORMATION_OFFSET = 15
BATTLES = ('duel', *ENCOUNTERS)
TRAVEL = ('walk','split','search')
# Each bend starts at north-east and rotates clockwise. Both halves carry the cart.
TRACK = [2,1,2,1,0,3,0,3]


def trainer(i):
    return dict(name='',look=i,partner=-1,owned=[],team=[],pos=[330+32*i,190],face=0)

class Adventure:
    def __init__(self):
        self.players=[trainer(i) for i in range(2)]
        self.solo=False
        self.revision=0
        self.motto=[]
        self.notes=[]
        self.winner=-1
        self.preview=False
        self.explore=False
        self.field=None
        self.station_preview=False
        self.pet=10
        self.clues=[0,0]
        self.keeper=None
        self.decisions=[]
        self.record={}
        self.tickets=[]
        self.gym_losses=0
        self.rescue_losses=0
        self.before_battle=None
        self.fight=None
        self.paths=[[],[]]
        self.books=[Collection(),Collection()]
        self.awarded=set()
        self.go(0)

    def settle(self,battle):
        # A friendly duel rewards both trainers. In co-op, pay for each
        # defeated opponent once, even if the same encounter is retried.
        if self.kind=='duel':
            if self.index in self.awarded: return
            self.awarded.add(self.index)
            for i,p in enumerate(self.players):
                rival=PARTNERS[self.players[1-i]['partner']]['id']
                xp=experience(rival,self.before_battle[1-i]['level'],self.before_battle[i]['level'])
                self.books[i].earn(p['team'],xp)
            return
        units=battle.frames[0]['state']['units'] if battle.frames else {}
        for n,(species,level) in enumerate(self.opponents,1):
            if (self.index,n) in self.awarded: continue
            unit=units.get(f'b{n}_0')
            if battle.winner!='A' and (not unit or unit['hp']>0): continue
            self.awarded.add((self.index,n))
            for i,p in enumerate(self.players):
                # Process each knockout in turn so a level-up affects the next yield.
                current=self.books[i].records[p['partner']]['level']
                self.books[i].earn(p['team'],experience(species,level,current))

    def start_solo(self,rev,profile):
        if self.kind!='lobby' or self.revision!=rev or self.solo: return
        if not self.ready[0]:
            self.act(0,dict(action='ok',rev=rev,value=profile))
        if not self.ready[0] or self.kind!='lobby': return
        self.solo=True
        host=self.players[0]
        self.players[1].update(name='小岚' if host['name']!='小岚' else '阿澈',look=host['look']^1)
        self.go(self.opening())

    def opening(self):
        return stage('pick') if self.preview or self.explore else 1

    def go(self,index):
        if index==CHAPTER_TWO:
            for i,p in enumerate(self.players):
                p.update(pos=[528+(-1 if i==0 else 1)*FORMATION_OFFSET,306],face=0)
            self.paths=[[],[]]
        if index==CHAPTER_ONE:
            for i,p in enumerate(self.players):
                p.update(pos=[377+i*30,70],face=0)
            self.paths=[[],[]]
        self.index=index
        self.scene=STORY[index].copy()
        self.kind=self.scene['kind']
        self.revision+=1
        self.ready=[False,False]
        self.answers=[None,None]
        # Let the solo companion finish the separate errand while the player
        # reads the next line and heads back. Both still have to reach the tower.
        via = self.paths[1] if self.solo and self.kind in ('talk','walk') else []
        self.paths=[[],via]
        self.wait_for_player=False
        self.axes=[None,None]
        self.fight=None
        if self.kind=='talk':
            dialogue(self.scene,self.players,self.winner,self.motto,self.tickets,self.preview,
                     self.pet,self.clues,self.keeper,self.record)
        if self.kind=='rails':
            self.track=[3,0,3,2,2,1,2,0]
        if self.kind=='signal':
            self.signal=0
            self.lit=[]
            self.pattern=[0,2,1,0,1,2]
        if self.kind in BATTLES:
            picks=[battle_team(p) for p in self.players]
            self.before_battle=[]
            for book,p in zip(self.books,self.players):
                index=p['partner']
                self.before_battle.append(book.records.setdefault(index,describe(index,0)))
            self.opponents=ENCOUNTERS.get(self.kind,())
            if self.preview and (self.station_preview or self.kind=='gym'):
                self.opponents=tuple((species,1) for species,_ in self.opponents)
            losses={'rescue':self.rescue_losses,'gym':self.gym_losses}.get(self.kind,0)
            gates=[record['gates'] for record in self.before_battle]
            gates.extend(evolution_gates(level) for _,level in self.opponents)
            self.fight=Match(picks,self.solo,opponents=[species for species,_ in self.opponents],
                             gates=gates,retry_balls=min(2,losses))
        if self.solo:
            if self.kind in TRAVEL:
                origin = via[-1] if via else self.players[1]['pos']
                self.paths[1] = via + self.goal_path(1,origin)
                self.wait_for_player = self.kind=='walk' and not via
            elif self.kind=='inspect':
                self.act(1,dict(rev=self.revision,action='ok',value=self.players[1]['partner']%2))
            elif self.kind=='ticket':
                self.act(1,dict(rev=self.revision,action='ok',value=1 if self.winner==0 else 0))
            elif self.kind=='vote':
                self.act(1,dict(rev=self.revision,action='ok',value=0 if self.motto else 1))
            elif self.kind in ('talk','photo','postcard','result','tickets','letter','evidence'):
                self.ready[1]=True

    async def advance_match(self):
        battle=self.fight
        await battle.tick()
        if battle.over<3.5: return
        if battle.winner!='error':
            self.settle(battle)
        if battle.winner=='error' or (self.kind in ('rescue','gym') and battle.winner!='A'):
            if self.kind=='rescue' and battle.winner!='error':
                self.rescue_losses+=1
            if self.kind=='gym' and battle.winner!='error':
                self.gym_losses+=1
            if battle.winner=='error':
                self.before_battle=None
            self.fight=None
            self.kind='retry'
            self.ready=[False,self.solo]
            self.revision+=1
            self.scene=dict(kind='retry',text='对战连接中断' if battle.winner=='error' else
                            '阿枫把两枚徽章放回了盒子' if STORY[self.index]['kind']=='gym' else '先退回岸边')
            return
        self.record[self.kind]=battle.winner
        if self.kind=='duel':
            self.winner={'A':0,'B':1}.get(battle.winner,-1)
        self.go(self.index+1)

    def goal(self,i):
        if self.kind=='search': return SEARCH[i][0]
        if self.kind=='split': return ('shed','tree')[i]
        return self.scene.get('place')

    def stand_at(self,i):
        x,y,_=PLACES[self.goal(i)]
        return [x+(-FORMATION_OFFSET if i==0 else FORMATION_OFFSET),y]

    def goal_path(self,i,start):
        dest=self.stand_at(i)
        # The long straight across town has two paths. Only the destination
        # shortcut uses the lower path; manual movement always follows its input.
        if i==1 and self.goal(i)=='light' and math.dist(start,(199,152))<24:
            via=[[233,179],[610,179]]
            return path(start,via[0])+path(via[0],via[1])+path(via[1],dest)
        return path(start,dest)

    def on_map(self,x,y):
        return land(x,y) and (self.index<CHAPTER_ONE or y<=324)

    def beside_friend(self,i):
        x,y=self.players[1-i]['pos']
        pos=self.players[i]['pos']
        if math.dist(pos,(x,y))<=30:
            return [round(v) for v in pos]
        spots=[[round(x+dx),round(y+dy)] for dx,dy in
               ((-30,0),(30,0),(0,-34),(0,34),(-22,-25),(22,25),(22,-25),(-22,25))]
        return min((q for q in spots if land(*q)),key=lambda q:math.dist(q,pos),default=None)

    def revision_for(self,i):
        return self.revision + (self.field.changes[i] if self.field else 0)

    def view(self,i):
        scene=self.field.view(i) if self.field else self.scene.copy()
        if self.kind=='signal':
            scene.update(done=self.signal,lit=self.lit,role='read' if self.signal%2==i else 'send')
            if self.signal%2==i: scene['color']=self.pattern[self.signal]
        players=self.players
        if self.kind=='rails':
            scene.update(track=self.track.copy(),connected=self.track==TRACK)
        if self.kind=='result' and scene['battle'] in ('post','orchardBattle'):
            scene['winner']=self.record.get(scene['battle'])
        if self.kind=='evidence':
            scene.update(kind='talk',who=PLACES[SEARCH[i][0]][2],text=SEARCH[i][3][self.clues[i]][1])
        if self.kind=='inspect':
            _,_,question,objects=SEARCH[i]
            scene.update(text=question,options=[o[0] for o in objects],pending=self.answers[i])
        if self.kind=='homeChoice':
            scene['pending']=self.answers[i]
        if self.kind=='ticket':
            scene['text']=scene['text'].format(other=players[1-i]['name'])
            scene['pending']=self.answers[i]
        if self.kind in TRAVEL:
            if self.kind=='search': scene['goal']=SEARCH[i][1]
            scene['target']=self.goal(i)
            scene['goal']=scene['goal'].format(other=self.players[1-i]['name'])
            scene['dest']=self.paths[i][-1] if self.paths[i] else None
        if self.kind=='pick':
            # Pending selections are private. Ownership changes on joint confirmation only.
            scene['pending']=self.answers[i]
        outcome=None
        if self.kind in ('result','retry') and self.before_battle:
            # Records are replaced when XP changes. Keep the original throughout both confirmations.
            before=self.before_battle[i]
            after=self.books[i].records.get(players[i]['partner'],before)
            outcome=dict(start=before['level'],level=after['level'],gained=after['xp']-before['xp'],
                         evolutions=[j for j,gate in enumerate(before['gates'])
                                     if gate and not after['gates'][j]])
        fight=self.fight.meta if self.fight else None
        if self.field and self.field.fights[i]:
            fight=self.field.fights[i].meta(i)
        return dict(explore=self.explore,outcome=outcome,journal=self.books[i].records.copy(),solo=self.solo,players=[dict(p,owned=p['owned'].copy(),team=p['team'].copy(),offline=bool(self.field and self.field.offline[k])) for k,p in enumerate(players)],ready=self.ready.copy(),scene=scene,step=self.index,
            rev=self.revision_for(i),fight=fight,win=self.winner,
            pet=self.pet, keeper=self.keeper, decisions=self.decisions, results=self.record.copy(),
            stationPreview=self.station_preview, motto=self.motto,notes=self.notes,tickets=self.tickets,preview=self.preview,**SETTINGS[self.index])

    def choose(self,i,val):
        if self.kind!='pick' or self.players[i]['owned'] or not valid(val): return
        self.answers[i]=val.copy()
        if self.solo:
            self.answers[1]=[(val[0]+1)%len(PARTNERS)]
            self.ready[1]=True
        self.ready[i]=True
        if all(self.ready):
            for book,player,team in zip(self.books,self.players,self.answers):
                book.earn(team,0)
                player.update(owned=team.copy(),team=team.copy(),partner=team[0])
            if self.explore:
                self.kind='field'
                self.scene=dict(kind='field')
                self.field=Field(self.players,self.solo)
                self.ready=[False,False]
                self.revision+=1
                return
            # The foundling must have its own journal record, even with two identical starters.
            starters={p['partner'] for p in self.players}
            self.pet=next(n for n in (10,5,6) if n not in starters)
            self.go(CHAPTER_TWO if self.station_preview else CHAPTER_ONE if self.preview else self.index+1)

    def stop(self,i):
        if self.field: self.field.stop(i)
        self.axes[i]=None
        self.paths[i]=[]

    def act(self,i,msg):
        if not isinstance(msg,dict) or msg.get('rev')!=self.revision_for(i): return
        action=msg.get('action')
        val=msg.get('value')
        p=self.players[i]
        if self.field: return self.field.act(i,action,val)
        if action=='cancel' and self.kind in ('lobby','pick',*TRAVEL) and self.ready[i]:
            self.ready[i]=False
            return
        if self.ready[i]: return
        if self.kind=='rails':
            if self.track==TRACK:
                if action!='ok': return
            else:
                if action!='turn' or not isinstance(val,dict): return
                tile=val.get('tile')
                if type(tile)!=int or not 0<=tile<8 or (tile%4)//2!=i: return
                # Independent bends may turn on the same network frame.
                if type(val.get('angle'))!=int or val['angle']!=self.track[tile]: return
                self.track[tile]=(self.track[tile]+1)%4
                if self.solo:
                    for j in (2,3,6,7):
                        if self.track[j]!=TRACK[j]:
                            self.track[j]=TRACK[j]
                            break
                if self.track==TRACK:
                    self.ready[1]=self.solo
                    self.revision+=1
                return
        if self.kind in BATTLES:
            return self.fight.action(i,action,val)
        if self.kind=='signal':
            if action!='lamp' or type(val)!=int or not 0<=val<3: return
            if i==self.signal%2:
                self.lit=[val]
                if self.solo:
                    # Only echo the signal the player actually sent.
                    self.act(1,dict(rev=self.revision,action='lamp',value=val))
            elif self.lit:
                if val==self.pattern[self.signal]:
                    self.signal+=1
                    self.lit=[]
                    self.revision+=1
                    if self.signal==len(self.pattern): self.go(self.index+1)
                    elif self.solo and self.signal%2:
                        self.lit=[self.pattern[self.signal]]
                else:
                    self.lit=[self.lit[0],val]
            return
        if self.kind in TRAVEL:
            gx,gy,_=PLACES[self.goal(i)]
            if action=='axis':
                if (isinstance(val,list) and len(val)==2 and
                    all(type(v) in (float,int) and -1<=v<=1 for v in val)):
                    self.stop(i)
                    dx,dy=val
                    magnitude=math.hypot(dx,dy)
                    if magnitude>.05:
                        speed=max(1,magnitude)
                        self.axes[i]=(dx/speed,dy/speed,.36)
                return
            if action=='move':
                if val=='goal':
                    self.stop(i)
                    self.paths[i]=self.goal_path(i,p['pos'])
                    return
                if val=='friend': val=self.beside_friend(i)
                if isinstance(val,list) and len(val)==2 and all(type(v)==int for v in val) and self.on_map(*val):
                    self.stop(i)
                    self.paths[i]=path(p['pos'],val)
                return
            if action!='ok' or math.dist(p['pos'],(gx,gy))>36: return
            p['face']=0
        if action!='ok': return
        if self.kind=='lobby':
            if not isinstance(val,dict): return
            name,look=val.get('name'),val.get('look')
            if type(look)!=int or not 0<=look<8 or not isinstance(name,str): return
            name=''.join(c for c in name if c.isalnum() or c in ' ·_-').strip()[:8]
            if not name: return
            p.update(name=name,look=look)
        elif self.kind=='pick':
            return self.choose(i,val)
        elif self.kind in ('vote','ticket','inspect','homeChoice'):
            if type(val)!=int or val not in (0,1): return
            self.answers[i]=val
            if self.solo and self.kind=='homeChoice':
                self.answers[1]=val
                self.ready[1]=True
        elif self.kind=='end': return
        self.ready[i]=True
        self.stop(i)
        if self.solo and self.kind=='split' and i==0 and not self.ready[1]:
            self.go(self.index+1)
        elif all(self.ready):
            if self.kind=='lobby': return self.go(self.opening())
            if self.kind=='inspect':
                self.clues=self.answers.copy()
            if self.kind=='homeChoice':
                self.decisions=self.answers.copy()
                # An invitation needs a willing carer. When both offer, the trainer
                # who searched the mailbox carries the shared companion.
                if 0 in self.decisions:
                    self.keeper=self.decisions.index(0)
                    player=self.players[self.keeper]
                    player['owned'].append(self.pet)
                    self.books[self.keeper].earn([self.pet],0)
            if self.kind=='ticket':
                self.tickets=[self.scene['options'][n] for n in self.answers]
            if self.kind=='vote':
                if not self.motto: self.motto=self.answers
                else: self.notes=[self.scene['options'][n] for n in self.answers]
            self.go(self.index+(0 if self.kind=='retry' else 1))

    def tick(self,dt):
        if self.field: return self.field.tick(dt)
        moving=False
        if self.wait_for_player and (self.axes[0] or self.paths[0] or self.ready[0]):
            self.wait_for_player=False
        for i,p in enumerate(self.players):
            route=self.paths[i]
            axis=self.axes[i]
            if not route and not axis: continue
            companion=self.solo and i==1
            if companion and self.wait_for_player: continue
            speed=COMPANION_SPEED if companion else WALK_SPEED
            moving=True
            x,y=p['pos']
            if axis:
                dx,dy,ttl=axis
                self.axes[i]=(dx,dy,ttl-dt) if ttl>dt else None
                # Slide along solid edges. Small steps cannot tunnel through buildings.
                travel=speed*min(ttl,dt)
                while travel>0:
                    step=min(3,travel)
                    if land(x+dx*step,y): x+=dx*step
                    if land(x,y+dy*step): y+=dy*step
                    travel-=step
            else:
                travel=speed*dt
                while route and travel>0:
                    tx,ty=route[0]
                    dx,dy=tx-x,ty-y
                    dist=math.hypot(dx,dy)
                    if dist<=travel:
                        x,y=route.pop(0)
                        travel-=dist
                    else:
                        x+=dx*travel/dist
                        y+=dy*travel/dist
                        break
            if dx or dy:
                p['face']=round(math.atan2(-dx,dy)*4/math.pi)%8
            p['pos']=[x,y]
        if self.solo and self.kind in TRAVEL and not self.ready[1] and not self.paths[1]:
            self.act(1,dict(rev=self.revision,action='ok'))
            return True
        return moving
