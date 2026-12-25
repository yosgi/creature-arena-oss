"""The change of shift in the shops (activities/life.py): one of the two serves at every moment, they
keep apart, and nobody appears or vanishes anywhere but at the door. The button of the page
(web/field/nearby.js) is asked along the way too."""
import json
import subprocess
import unittest
from math import dist
from pathlib import Path

from activities.life import GOODS, HOUR, KEEPERS, PEOPLE
from field.wild import Field
from world.furniture import FURNITURE
from world.regions import GATES, MAPS, OUTDOORS, TILE, cell, center, clear, counter_cell, keeper_cell

SHOPS = [n for n in KEEPERS if n < len(PEOPLE)]
STEP = .075
WEB = Path(__file__).resolve().parents[1]/'web'
CODE = """
const [url,cases]=[%s,JSON.parse((await import('node:fs')).readFileSync(0,'utf8'))]
const W=await import(url+'world.js'), C=await import(url+'field/context.js'), n=await import(url+'field/nearby.js')
W.initWorld({field:{tile:24,forms:{},zones:[],rooms:[],looks:[],items:{}},partners:[]},{})
console.log(JSON.stringify(cases.map(({map,scenes},region)=>{
  W.enterRegion(region,{...map,item:'x'})
  const [a,b]=map.room.counter, pos=[a*24+12,b*24+12]
  return [0,1].map(seat=>scenes.map(q=>{
    const me={face:4,pos,region}, other={face:0,pos:[-900,-900],region}
    C.setState({players:seat?[other,me]:[me,other],scene:{counter:true,lines:[null,null],signs:[],routes:[],glints:[],trip:null,...q}},seat)
    n.promptNear(...pos)
    return n.interactPick?.id??null
  }))
})))
"""


def shift(n, hour):
    """The field from a minute before this hour until everybody is where they belong. Yields it every
    tick, with somebody in the shop who looks on."""
    f = Field([dict(partner=0), dict(partner=1)], False, seed=42)
    f.solo = True
    f.act(0, 'rest', 20 if hour == 6 else 8)
    f.solo = False
    f.life.offset = (hour+24)*HOUR-HOUR/60-f.now
    for p in f.players:
        p.update(region=n+OUTDOORS, pos=center(*counter_cell(n+OUTDOORS)))
    for _ in range(int(9*HOUR/STEP)):
        f.now += STEP
        f.life.tick(f, STEP)
        yield f


class Shift(unittest.TestCase):
    def test_all_shops_through_both_changes(self):
        self.assertEqual(5, len(SHOPS))
        cases, wants = [], []
        for n in SHOPS:
            z, name = n+OUTDOORS, KEEPERS[n][0]
            desk, door = center(*keeper_cell(z)), center(*(GATES[z][0][k] for k in 'xy'))
            scenes = []
            for hour in (6, 18):
                before, met, order, stops, back = {}, False, [], [], 0
                for f in shift(n, hour):
                    scene, here = f.life.view(f, 0), {}
                    self.assertEqual(scene.get('keeper'), f.life.view(f, 1).get('keeper'))
                    owner, helper = f.life.residents[n], f.life.residents[n].assistant
                    if owner.z == z:
                        here['owner'] = tuple(owner.pos)
                    if helper.pos:
                        here['helper'] = tuple(helper.pos)
                    with self.subTest(shop=name, hour=hour, at=scene['minutes'], here=here):
                        # one of them serves, and is drawn once
                        self.assertNotEqual(f.life.serving(n), bool(scene.get('keeper')))
                        self.assertEqual('helper' in here, bool(scene.get('keeper') or scene.get('leaving')))
                        self.assertFalse(scene.get('keeper') and scene.get('leaving'))
                        if len(here) == 2:
                            met = True
                            self.assertGreaterEqual(dist(*here.values()), 23.5)
                        for who, pos in here.items():
                            # A straight way may graze a corner.
                            self.assertTrue(any(clear(center(*cell((pos[0]+a, pos[1]+b))), z)
                                                for a in (-2, 2) for b in (-2, 2)))
                            if who in before:
                                self.assertLess(dist(pos, before[who]), 3)
                            elif before:
                                self.assertLess(dist(pos, door), 1.1*TILE, who+' comes')
                        for who in set(before)-set(here):
                            self.assertLess(dist(before[who], door), 3, who+' goes')
                        if scene.get('keeper') is None:
                            self.assertLess(dist(owner.pos, desk), 7)
                    if hour == 6 and stops[-1:] == ['aside'] and 'helper' in before:
                        back += dist(helper.pos, desk) > dist(before['helper'], desk)+.01
                    before = here
                    stop = {tuple(desk): 'desk', tuple(helper.aside): 'aside'}.get(here.get('helper'))
                    if not helper.moving and stops[-1:] != [stop]:
                        stops.append(stop)
                    if stops[-1:] == ['desk'] and helper.moving and hour == 18:
                        self.assertIn(tuple(owner.pos)[0:2], (tuple(helper.wait),), 'steps aside too early')
                    serves = 'helper' if scene.get('keeper') else 'owner'
                    if order[-1:] != [serves]:
                        order.append(serves)
                    keep = {k: scene.get(k) for k in ('people', 'keeper', 'leaving')}
                    if not scenes or scenes[-1] != keep:
                        scenes.append(keep)
                        wants.append((len(cases), {'talk': n} if serves == 'owner' else 'counter'))
                self.assertTrue(met, name)
                # No step back once they have gone.
                self.assertEqual([None, 'aside', 'desk'] if hour == 6 else ['desk', 'aside', None], stops, name)
                self.assertEqual(0, back, name+' turns back')
                self.assertEqual(['owner', 'helper'] if hour == 6 else ['helper', 'owner'], order)
                self.assertEqual({'owner'} if hour == 18 else {'helper'}, set(here))
            data = MAPS[z]
            cases.append(dict(scenes=scenes, map=dict(
                rows=data['rows'], inspect=data['inspect'], gates=[], room=data['room'],
                furniture=[[f[0], *f[1:5], f[0]] for f in FURNITURE[n]])))
        done = subprocess.run(['node', '--input-type=module', '-e', CODE % json.dumps(WEB.as_uri()+'/')],
                              input=json.dumps(cases), capture_output=True, text=True, timeout=120)
        self.assertEqual(0, done.returncode, done.stderr[-1500:])
        got = json.loads(done.stdout)
        for seat in (0, 1):
            self.assertEqual([w for _, w in wants], [pick for case in got for pick in case[seat]])

    def test_the_goods_open_at_every_moment(self):
        for n in SHOPS:
            for hour in (6, 18):
                for k, f in enumerate(shift(n, hour)):
                    if k % 9:
                        continue
                    i = k//9 % 2
                    f.life.speak(f, i, n, True)
                    panel = f.life.talk[i]
                    with self.subTest(n=n, hour=hour, k=k):
                        self.assertIn(panel['name'], (KEEPERS[n][0], PEOPLE[n][0]))
                        self.assertTrue(panel['offers'] or not GOODS[n])
                    f.life.talk[i] = None

    def test_who_is_asked_the_way_holds_up_the_change_but_not_the_shop(self):
        n = SHOPS[0]
        for k, f in enumerate(shift(n, 6)):
            if k == 5:
                f.life.speak(f, 0, n, False)
        self.assertTrue(f.life.serving(n))
        self.assertEqual(f.life.residents[n].assistant.pos, f.life.residents[n].assistant.aside)


class Doorway(unittest.TestCase):
    def test_an_owner_held_in_the_doorway_goes_back_inside_at_night(self):
        """A talk begun on the way out in the morning and left open until the evening: they were left
        standing in the doorway all night."""
        for n in SHOPS:
            z, door = n+OUTDOORS, None
            for where in ('on the way', 'in the doorway'):
                f = Field([dict(partner=0), dict(partner=1)], False, seed=1)
                f.solo = True
                f.act(0, 'rest', 20)
                f.solo = False
                life, door = f.life, center(*(GATES[z][0][k] for k in 'xy'))
                life.offset = 30*HOUR-1-f.now
                for p in f.players:
                    p.update(region=z, pos=center(*counter_cell(z)))
                owner = life.residents[n]
                desk, near = center(*keeper_cell(z)), 30 if where == 'on the way' else 4
                for _ in range(int(9*HOUR/STEP)):
                    f.now += STEP
                    life.tick(f, STEP)
                    if owner.z == z and not life.night(f.now) and dist(owner.pos, desk) > 30 and dist(owner.pos, door) < near:
                        break
                with self.subTest(shop=PEOPLE[n][0], held=where):
                    self.assertEqual(z, owner.z)
                    life.speak(f, 0, n, False)
                    while not life.night(f.now) or life.hour(f.now) < 19:
                        f.now += STEP
                        life.tick(f, STEP)
                    self.assertEqual(z, owner.z)
                    life.talk[0] = None
                    for _ in range(int(3*HOUR/STEP)):
                        f.now += STEP
                        life.tick(f, STEP)
                    self.assertTrue(life.serving(n))
                    self.assertIsNone(owner.assistant.pos)

    def test_in_a_doorway_the_key_leads_through_it_whoever_stands_there(self):
        """Every door and way of every map, for both seats, with people, the shop's helper, the
        friend and a wild partner in the same place, whatever the key said before. While a beaten one can
        be caught, the way out is on the small key."""
        maps = [dict(rows=m['rows'], inspect=m.get('inspect'), gates=GATES[z], furniture=[], room=m.get('room'))
                for z, m in enumerate(MAPS)]
        code = """
const [url,maps,outdoors]=[%s,JSON.parse((await import('node:fs')).readFileSync(0,'utf8')),%d]
const W=await import(url+'world.js'), C=await import(url+'field/context.js'), n=await import(url+'field/nearby.js'), A=await import(url+'actions.js')
W.initWorld({field:{tile:24,forms:{},zones:maps.slice(0,outdoors).map(()=>({name:'x'})),rooms:[],looks:[],items:{},regionIds:[]},partners:[]},{})
const bad=[], clock=performance.now.bind(performance); let asked=0, later=0
performance.now=()=>clock()+later   // the key rests for a second after coming in
// standing in front, knocked down behind, knocked down in front with no ball left
const WILD=[{front:true,rate:90},{front:false,down:9,rate:90},{front:true,down:9,rate:90,empty:true}]
maps.forEach((map,region)=>{ W.enterRegion(region,{...map,item:'x'})
  map.gates.forEach((g,k)=>{ for(const [u,v] of [[0,0],[-9,-9],[9,8]]) for(const seat of [0,1]) for(let face=0;face<8;face++) {
    const pos=[g.x*24+12+u,g.y*24+12+v], me={face,pos,region}, other={face:0,pos,region}, who=(a,b)=>[7,'甲',3,a,b,0,0,false]
    const base={counter:true,lines:[null,null],signs:[],routes:[],glints:[],trip:null,people:[],keeper:null}
    C.setState({players:seat?[other,me]:[me,other],scene:base},seat); n.promptNear(...pos); later+=5000
    for(const more of [{people:[who(g.x,g.y)]},{people:[who(g.x,g.y-1),who(g.x+1,g.y),who(g.x,g.y+1)]},{keeper:['乙',1,'plain',g.x,g.y-.4,'']},{trip:{spots:[{id:'s',x:g.x,y:g.y,name:'丙',kind:'talk',trainer:1}]}},{people:[who(g.x+1,g.y)],trip:{eggs:{scene:{cast:{x:{at:pos}}}}}}]) {
      C.setState({players:seat?[other,me]:[me,other],scene:{...base,...more}},seat)
      n.promptNear(...pos)
      if(n.interact===null) { later+=1100; n.promptNear(...pos) }
      n.promptNear(...pos)
      const got=A.decide({interact:A.interactCandidate(n.interactPick),wild:{d:0,reach:true,...WILD[asked%%3]},counter:n.deskNear?'near':false},'throw')
      const door=asked++%%3===1?got.primary==='throw'&&got.chip==='interact':got.primary==='interact'
      if(n.interact!==k||!door)bad.push([region,k,seat,face,n.interact,got.primary])
    } } }) })
// One step aside whoever watches a scene is offered nothing, not even the door.
W.enterRegion(0,{...maps[0],item:'x'})
const g=maps[0].gates[0], pos=[g.x*24-12,g.y*24+12], watcher={face:6,pos,region:0}
C.setState({players:[watcher,watcher],scene:{counter:false,lines:[null,null],signs:[],routes:[],glints:[],people:[],trip:{eggs:{scene:{cast:{x:{at:pos}}}}}}},0)
n.promptNear(...pos)
if(n.interact!==null||n.interactPick)bad.push('beside')
console.log(JSON.stringify([asked>9000,bad.length,bad.slice(0,5)]))
""" % (json.dumps(WEB.as_uri()+'/'), OUTDOORS)
        done = subprocess.run(['node', '--input-type=module', '-e', code], input=json.dumps(maps),
                              capture_output=True, text=True, timeout=120)
        self.assertEqual(0, done.returncode, done.stderr[-1500:])
        self.assertEqual([True, 0, []], json.loads(done.stdout))

    def test_a_catch_in_front_of_a_doorway_is_not_lost_to_the_door(self):
        """The throw has the large key and the door the small one, whatever the key said before, also
        when the friend invites, a partner wants out of its ball or one sits on a mount: getting off is on the third."""
        code = """
const url=%s, A=await import(url+'actions.js'), M=await import(url+'mounts.js'), {pickMate}=await import(url+'field/mate.js'), out=new Set()
for(const prev of [null,'interact','throw','challenge']) for(const d of [0,6,16]) for(const wd of [4,16,40,90]) for(const front of [true,false]) {
  const got=A.decide({interact:A.interactCandidate({kind:'door',id:0,d,front,doorway:true}),wild:{d:wd,front:true,reach:true,down:9,rate:90}},prev)
  const kept=[]
  for(const offer of [null,{by:1,id:4,kind:'five'}]) for(const ball of [null,['a','pichu',false]]) for(const ride of [[],[['off','','land'],['pet','','rapidash']],[['on','land','rapidash']]]) {
    const r={...got}, rides=M.pickRide(r,M.offers({forms:{rapidash:['x']}},{trip:{mount:{do:ride}}}),'door',true)
    const mate=pickMate(r,{b:{near:true,offer},me:0,name:'x',busy:true})
    A.ballChip(r,{ball})
    kept.push(rides.length===(ride[0]?.[0]==='off'?1:0)&&(r.extra==='rideSide')===!!rides.length&&!mate&&r.primary===got.primary&&r.chip===got.chip) }
  out.add([got.primary,got.chip,kept.every(Boolean)].join(' ')) }
// The same with anything else beside the creature.
const plain=()=>({primary:'throw',chip:'interact'}), a=plain(), b=plain(), d=plain()
pickMate(a,{b:{near:true,offer:{by:1,id:4,kind:'five'}},me:0,name:'x'}); A.ballChip(b,{ball:['a','pichu',false]})
M.pickRide(d,M.offers({forms:{rapidash:['x']}},{trip:{mount:{do:[['off','','land']]}}}),'door',true)
out.add([a.chip,b.chip,d.chip].join(' '))
console.log(JSON.stringify([...out]))
""" % json.dumps(WEB.as_uri()+'/')
        done = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True, timeout=60)
        self.assertEqual(0, done.returncode, done.stderr[-1500:])
        self.assertEqual(['throw interact true', 'interact interact interact'], json.loads(done.stdout))


if __name__ == '__main__':
    unittest.main()
