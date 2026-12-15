import math
from bridge import Match
from growth import Collection
from story import STORY, SETTINGS, PLACES, land, path
from roster import PARTNERS, valid, battle_team

WALK_SPEED = 60  # world pixels per second, for both humans
COMPANION_SPEED = 56
FORMATION_OFFSET = 15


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
        self.fight=None
        self.paths=[[],[]]
        self.books=[Collection(),Collection()]
        self.awarded=set()
        self.go(0)

    def reward(self, milestone, amount, frames=None):
        if milestone in self.awarded:
            return
        for seat, book in enumerate(self.books):
            team=self.players[seat]['team']
            if frames:
                frame=frames[seat]
                state=frame['state']
                active=state['active'].get(frame['side'])
                unit=state['units'].get(active)
                if not unit or unit['hp']<=0:
                    continue
                team=[team[int(unit['slot'])]]
            book.earn(team,amount)
        self.awarded.add(milestone)


    def start_solo(self,rev,profile):
        if self.kind!='lobby' or self.revision!=rev or self.solo: return
        if not self.ready[0]:
            self.act(0,dict(action='ok',rev=rev,value=profile))
        if not self.ready[0] or self.kind!='lobby': return
        self.solo=True
        host=self.players[0]
        self.players[1].update(name='小岚' if host['name']!='小岚' else '阿澈',look=host['look']^1)
        self.go(self.index+1)

    def go(self,index):
        if index and index==self.index+1 and self.scene.get('xp'):
            self.reward(('story',self.index),self.scene['xp'])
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
            a,b=self.players
            w=self.winner
            photo = ('再往左走一步。好，就这儿。' if self.motto == [0,0] else
                     '椅子别搬，我往旁边站站。' if self.motto == [1,1] else
                     '我把相机往后挪点。这样，海和椅子都拍得进。')
            result = ('平手。两个人同时去掏零钱。' if w < 0 else
                      self.players[w]['name']+'赢了。'+self.players[1-w]['name']+'刚掏出零钱——')
            words=dict(A=a['name'],B=b['name'],result=result,photo=photo)
            self.scene['speaker']={'{A}':a['look'], '{B}':b['look'], '林博士':8,
                                   '船匠阿婆':9}.get(self.scene['who'])
            for k in ('text','who'): self.scene[k]=self.scene[k].format(**words)
        if self.kind=='signal':
            self.signal=0
            self.lit=[]
            self.pattern=[0,2,1,0,1,2]
        if self.kind in ('duel','rescue'):
            self.fight=Match(self.kind=='rescue',[battle_team(p) for p in self.players],self.solo)
        if self.solo:
            if self.kind in ('walk','split'):
                origin = via[-1] if via else self.players[1]['pos']
                self.paths[1] = via + self.goal_path(1,origin)
                self.wait_for_player = self.kind=='walk' and not via
            elif self.kind=='vote':
                self.act(1,dict(rev=self.revision,action='ok',value=0 if self.motto else 1))
            elif self.kind in ('talk','photo'):
                self.ready[1]=True

    async def advance_match(self):
        battle=self.fight
        battle.gates=[book.gates(p['team']) for book,p in zip(self.books,self.players)]
        await battle.tick()
        if battle.frames and battle.winner!='error':
            # Only simulated time counts. Replaying the rescue cannot pay the same ticks twice.
            elapsed=battle.frames[0]['state']['elapsed']
            tick=min(6,int((elapsed+1e-6)/2))
            if tick:
                self.reward((self.index,tick),10,battle.frames)
        if battle.over<3.5: return
        if battle.winner=='error' or (self.kind=='rescue' and battle.winner!='A'):
            self.fight=None
            self.kind='retry'
            self.ready=[False,self.solo]
            self.revision+=1
            self.scene=dict(kind='retry',text='对战连接中断' if battle.winner=='error' else '先退回岸边')
            return
        self.reward(('finish',self.index),30)
        if self.kind=='duel':
            self.winner={'A':0,'B':1}.get(battle.winner,-1)
        self.go(self.index+1)

    def goal(self,i):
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

    def beside_friend(self,i):
        x,y=self.players[1-i]['pos']
        pos=self.players[i]['pos']
        if math.dist(pos,(x,y))<=30:
            return [round(v) for v in pos]
        spots=[[round(x+dx),round(y+dy)] for dx,dy in
               ((-30,0),(30,0),(0,-34),(0,34),(-22,-25),(22,25),(22,-25),(-22,25))]
        return min((q for q in spots if land(*q)),key=lambda q:math.dist(q,pos),default=None)

    def view(self,i):
        scene=self.scene.copy()
        if self.kind=='signal':
            scene.update(done=self.signal,lit=self.lit,role='read' if self.signal%2==i else 'send')
            if self.signal%2==i: scene['color']=self.pattern[self.signal]
        players=self.players
        if self.kind in ('walk','split'):
            scene['target']=self.goal(i)
            scene['goal']=scene['goal'].format(other=self.players[1-i]['name'])
            scene['dest']=self.paths[i][-1] if self.paths[i] else None
        if self.kind in ('pick','recruit'):
            # Pending selections are private. Ownership changes on joint confirmation only.
            scene['pending']=self.answers[i]
        return dict(journal=self.books[i].records,solo=self.solo,players=[dict(p) for p in players],ready=self.ready.copy(),scene=scene,step=self.index,
            rev=self.revision,fight=self.fight.meta if self.fight else None,win=self.winner,
            motto=self.motto,notes=self.notes,**SETTINGS[self.index])

    def choose(self,i,val):
        owned=self.players[i]['owned']
        if not valid(val): return
        if self.kind=='pick' and (owned or len(val)!=1): return
        if self.kind=='recruit' and not set(owned).issubset(val): return
        self.answers[i]=val.copy()
        if self.solo:
            # Give the rival a distinct companion and the same party size.
            available=[n for n in range(len(PARTNERS)) if n not in val and n not in self.players[1]['owned']]
            ai=self.players[1]['owned'].copy()
            if not ai:
                ai=[(val[0]+1)%len(PARTNERS)]
            self.answers[1]=ai+[n for n in available if n not in ai][:len(val)-len(ai)]
            self.ready[1]=True
        self.ready[i]=True
        if all(self.ready):
            for book,player,team in zip(self.books,self.players,self.answers):
                book.earn(team,0)
                player.update(owned=team.copy(),team=team.copy(),partner=team[0])
            self.go(self.index+1)

    def stop(self,i):
        self.axes[i]=None
        self.paths[i]=[]

    def act(self,i,msg):
        if not isinstance(msg,dict) or msg.get('rev')!=self.revision: return
        action=msg.get('action')
        val=msg.get('value')
        p=self.players[i]
        if action=='cancel' and self.kind in ('lobby','pick','recruit','walk','split') and self.ready[i]:
            self.ready[i]=False
            return
        if self.ready[i]: return
        if self.kind in ('duel','rescue'):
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
        if self.kind in ('walk','split'):
            gx,gy,_=PLACES[self.goal(i)]
            if action=='lead':
                if type(val)==int and val in p['owned']:
                    p['team']=[val]+[n for n in p['team'] if n!=val]
                    p['partner']=val
                return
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
                if isinstance(val,list) and len(val)==2 and all(type(v)==int for v in val) and land(*val):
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
        elif self.kind in ('pick','recruit'):
            return self.choose(i,val)
        elif self.kind=='vote':
            if type(val)!=int or val not in (0,1): return
            self.answers[i]=val
        elif self.kind=='end': return
        self.ready[i]=True
        self.stop(i)
        if self.solo and self.kind=='split' and i==0 and not self.ready[1]:
            self.go(self.index+1)
        elif all(self.ready):
            if self.kind=='vote':
                if not self.motto: self.motto=self.answers
                else: self.notes=[self.scene['options'][n] for n in self.answers]
            self.go(self.index+(0 if self.kind=='retry' else 1))

    def tick(self,dt):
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
        if self.solo and self.kind in ('walk','split') and not self.ready[1] and not self.paths[1]:
            self.act(1,dict(rev=self.revision,action='ok'))
            return True
        return moving
