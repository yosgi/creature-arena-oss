"""The single action key in the field: what gets the main key, what gets the second one, a button
that does not jump, and the colour and shape of outlines (web/actions.js, web/field.js).
"""
import json
import re
import shutil
import subprocess
import unittest
from pathlib import Path

WEB = Path(__file__).resolve().parents[1] / 'web'


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class ActionButton(unittest.TestCase):
    def run_node(self, body):
        script = ("const a=await import(%s); const f=await import(%s);%s"
                  % (json.dumps((WEB / 'actions.js').as_uri()), json.dumps((WEB / 'field.js').as_uri()), body))
        out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual('', out.stderr)
        return json.loads(out.stdout)

    # Candidates: talks are tier 0 (count as 24 pixels nearer), doors and items tier 1 (12
    # nearer), wild partners tier 2.
    PRELUDE = """
      const talk=d=>({act:'interact',d,tier:0}), door=d=>({act:'interact',d,tier:1})
      const wild=(d,o={})=>({act:'challenge',d,tier:2,...o})
      const down=(d,o={})=>({act:'throw',d,tier:2,closest:true,...o})
      const P=(c,prev,counter,peer)=>a.pickAction(c,prev,counter,peer)
      const out=x=>console.log(JSON.stringify(x))
    """

    def test_axiang_does_the_same_on_both_screens(self):
        """What he does depends on who is near him, not on who looks at the screen, and he only
        stops for a talk about himself (web/ranch_people.js)."""
        out = subprocess.run(['node', '--input-type=module', '-e', """
          const r = await import(%s)
          const players = [{ region: 2, pos: [500, 400] }, { region: 2, pos: [300, 300] }, { region: 1, pos: [290, 300] }]
          const seen = me => r.nearest(players, 2, 280, 300, players[me].pos)
          console.log(JSON.stringify([seen(0), seen(1), r.nearest([], 2, 0, 0, [7, 8]),
            r.theirTalk(['kid:jump'], false), r.theirTalk(['kid:jump', 'lamb:ear'], false), r.theirTalk([], true)]))
        """ % json.dumps((WEB / 'ranch_people.js').as_uri())], capture_output=True, text=True, timeout=30)
        self.assertEqual('', out.stderr)
        self.assertEqual([[300, 300], [300, 300], [7, 8], False, True, True], json.loads(out.stdout))

    def test_amu_does_not_walk_through_walls_to_his_lamb(self):
        out = subprocess.run(['node', '--input-type=module', '-e', """
          const r = await import(%s)
          const trip = { ranch: {}, spots: [{ id: 'ranch_sheep', awake: true }] }
          const from = pos => r.herder(trip, { pos }, [0, 0], .1).pos
          console.log(JSON.stringify([from([200, 500]), from([800, 700])[0] > 780]))
        """ % json.dumps((WEB / 'ranch_people.js').as_uri())], capture_output=True, text=True, timeout=30)
        self.assertEqual('', out.stderr)
        self.assertEqual([[32*24+12, 31*24+12], True], json.loads(out.stdout))

    def test_a_door_rests_for_whoever_has_just_come_through_it(self):
        r = self.run_node("""
          const n=await import(%s), came={x:100,y:100,t:5000}
          console.log(JSON.stringify([n.justCameIn(came,5100,100,100),n.justCameIn(came,6100,100,100),n.justCameIn(came,5100,112,100),n.justCameIn(null,5100,100,100)]))
        """ % json.dumps((WEB / 'field/nearby.js').as_uri()))
        self.assertEqual([True, False, False, False], r)

    def test_offer_text_never_repeats_the_verb(self):
        r = self.run_node("""
          console.log(JSON.stringify([a.offerText('阿牧'), a.offerText('抛绳',{verb:'抛绳'}), a.offerText('鸟窝',{verb:'查看',front:1}),
            a.offerText('',{verb:'前往',detail:'牧场'})]))""")
        self.assertEqual([{'detail': '阿牧'}, {'verb': '抛绳', 'detail': ''}, {'verb': '查看', 'front': 1, 'detail': '鸟窝'},
                          {'verb': '前往', 'detail': '牧场'}], r)

    def test_priority(self):
        r = self.run_node(self.PRELUDE + """
          out([
            P([talk(60),wild(30)]), P([talk(40),wild(30)]), P([door(60),wild(10)]), P([door(35),wild(30)]),
            P([talk(30),down(20)]), P([talk(20),down(30)]), P([door(50),down(20)]),
            P([wild(30)]), P([down(30)]), P([]), P([wild(20,{alt:'throw'})]),
            P([talk(40),wild(20,{alt:'throw'})]), P([door(60),wild(15,{alt:'throw'})]),
            P([talk(10),wild(30,{alt:'throw'})]), P([{act:'interact',d:70,tier:0},wild(29)]), P([door(67),wild(48)])])
        """)
        # people and things come before a wild partner, whatever the distances
        self.assertEqual({'primary': 'interact', 'chip': 'challenge'}, r[0])
        self.assertEqual({'primary': 'interact', 'chip': 'challenge'}, r[1])
        self.assertEqual({'primary': 'interact', 'chip': 'challenge'}, r[2])
        self.assertEqual({'primary': 'interact', 'chip': 'challenge'}, r[3])
        # throwing at a beaten one always has the large key, near or far, whatever else is there
        for n in (4, 5, 6):
            self.assertEqual({'primary': 'throw', 'chip': 'interact'}, r[n])
        self.assertEqual({'primary': 'challenge', 'chip': None}, r[7])
        self.assertEqual({'primary': 'throw', 'chip': None}, r[8])
        self.assertEqual({'primary': None, 'chip': None}, r[9])
        # a sneak throw is possible: battle plus the small second key for the ball
        self.assertEqual({'primary': 'challenge', 'chip': 'throw'}, r[10])
        self.assertEqual({'primary': 'interact', 'chip': 'throw'}, r[11])
        # a sneak throw works beside a door too
        self.assertEqual({'primary': 'interact', 'chip': 'throw'}, r[12])
        # when the partner is not on the main key, the second key throws instead of starting a
        # battle
        self.assertEqual({'primary': 'interact', 'chip': 'throw'}, r[13])
        self.assertEqual('interact', r[14]['primary'])
        self.assertEqual('interact', r[15]['primary'])

    def test_spot_still_reachable(self):
        # Walking to a story place with a wild partner at the heels: the key is the place's all along.
        r = self.run_node(self.PRELUDE + """
          let prev=null; const seq=[]
          for(const ds of [90,70,50,40,30,20,10]) { const x=P([door(ds),wild(25)],prev); prev=x.primary; seq.push(prev) }
          out(seq)
        """)
        self.assertEqual(['interact']*7, r)

    def test_partner(self):
        r = self.run_node(self.PRELUDE + """
          const ok={couch:false,solo:false,trip:{bot:false,invited:null,duelWait:0},me:{},peer:{region:3},region:3,busy:false,fishing:false,d:30}
          const A=a.peerAvailable
          out([P([],null,false,true), P([talk(40)],null,false,true), P([wild(30)],null,false,true),
               P([talk(40),wild(30)],null,false,true), P([wild(30,{alone:true})],null,false,true),
               A(ok), A({...ok,couch:true}), A({...ok,solo:true}), A({...ok,trip:{...ok.trip,bot:true}}),
               A({...ok,trip:{...ok.trip,invited:{host:1}}}), A({...ok,trip:{...ok.trip,duelWait:12}}),
               A({...ok,peer:{region:3,offline:true}}), A({...ok,peer:{region:4}}), A({...ok,peer:{region:3,battling:true}}),
               A({...ok,d:60}), A({...ok,fishing:true}), a.PEER_REACH])
        """)
        # a friend is only ever on the second key
        self.assertEqual({'primary': None, 'chip': 'duel'}, r[0])
        self.assertEqual({'primary': 'interact', 'chip': 'duel'}, r[1])
        # with a partner nearby the friend is not offered
        self.assertEqual({'primary': 'challenge', 'chip': None}, r[2])
        self.assertEqual({'primary': 'interact', 'chip': 'challenge'}, r[3])
        # a distant partner counts as well
        self.assertEqual({'primary': 'challenge', 'chip': None}, r[4])
        self.assertTrue(r[5])
        # couch, solo, AI, an open invitation, cooldown, offline, another zone, in battle, too
        # far, fishing
        self.assertEqual([False] * 10, r[6:16])
        self.assertEqual(48, r[16])

    def test_no_flicker(self):
        # Two things are nearest in turn by a little: the button stays on the first one and only
        # changes when the difference is large enough.
        r = self.run_node(self.PRELUDE + """
          let prev=null; const seq=[]
          const other=d=>({...door(d),act:'other'})
          for(const [dd,dw] of [[30,31],[34,30],[30,22],[36,25],[40,30],[48,20]]) {
            const x=P([door(dd),other(dw)],prev); prev=x.primary; seq.push(prev)
          }
          let prev2=null; const seq2=[]
          for(const [dt,dd] of [[30,40],[33,30],[30,34],[38,30]]) {
            const x=P([talk(dt),down(dd)],prev2); prev2=x.primary; seq2.push(prev2)
          }
          out([seq,seq2,a.KEEP_ACTION])
        """)
        self.assertEqual(['interact'] * 5 + ['other'], r[0])
        self.assertEqual(['throw'] * 4, r[1])  # twenty seconds on the large key
        self.assertEqual(12, r[2])

    def test_decide(self):
        # The complete decision of layoutActions (actions.decide): invitations leave the action
        # area alone, it is empty while fishing, the distance to a counter, and the rules for a
        # friend.
        r = self.run_node("""
          const peer={couch:false,solo:false,trip:{bot:false,invited:null,duelWait:0},me:{},peer:{region:3},region:3,busy:false,fishing:false,d:30}
          const invited={...peer,trip:{...peer.trip,invited:{host:1,ticket:3}}}
          const wildT={d:15,reach:true,down:0,rate:40,reason:'',empty:false}
          const door={act:'interact',d:60,tier:1}
          const D=o=>a.decide(o)
          console.log(JSON.stringify([
            D({interact:door,wild:wildT,peer}), D({interact:door,wild:wildT,peer:invited}),
            D({interact:door,peer}), D({interact:door,peer:invited}), D({interact:door,peer:{...peer,couch:true}}),
            D({interact:door,peer:{...peer,trip:{...peer.trip,duelWait:20}}}),
            D({interact:door,wild:wildT,peer,fishing:true}), D({interact:{act:'interact',d:30,tier:1},counter:'near'}),
            D({interact:{act:'interact',d:30,tier:1},counter:'far'}), D({counter:'far'}),
            D({wild:{...wildT,down:17,rate:64}}), D({wild:{...wildT,down:17,rate:64,empty:true}}),
            D({wild:{...wildT,rate:40,empty:true}}), D({wild:{...wildT,rate:0,reason:'先对战'}})]))
        """)
        self.assertEqual({'primary': 'interact', 'chip': 'throw'}, r[0])
        self.assertEqual(r[0], r[1])  # an invitation does not take the action area
        self.assertEqual({'primary': 'interact', 'chip': 'duel'}, r[2])
        # already invited: no second invitation is offered
        self.assertEqual({'primary': 'interact', 'chip': None}, r[3])
        self.assertEqual({'primary': 'interact', 'chip': None}, r[4])  # not on a shared screen
        self.assertEqual({'primary': 'interact', 'chip': None}, r[5])  # not during the cooldown
        # while fishing the action area belongs to the line
        self.assertEqual({'primary': None, 'chip': None}, r[6])
        self.assertEqual({'primary': 'counter', 'chip': 'interact'}, r[7])
        self.assertEqual({'primary': 'interact', 'chip': None}, r[8])
        self.assertEqual({'primary': None, 'chip': None}, r[9])
        self.assertEqual({'primary': 'throw', 'chip': None}, r[10])
        # without a ball it is grey and only shown when nothing else is there
        self.assertEqual({'primary': 'throw', 'chip': None}, r[11])
        # no balls left: no sneak throw
        self.assertEqual({'primary': 'challenge', 'chip': None}, r[12])
        self.assertEqual({'primary': 'challenge', 'chip': None}, r[13])

    def test_a_seat_you_stand_at_wins_over_a_passing_creature(self):
        """In front of the swing with a Hoppip drifting by: the swing keeps the main key and the
        battle goes to the second one. Away from the swing it is as usual.
        """
        r = self.run_node("""
          const wild={d:16,front:true,reach:true,down:0,rate:0,reason:'先对战',empty:false}
          const D=(d,id={play:'mead_swing'},kind='spot')=>a.decide({interact:a.interactCandidate({id,kind,d,front:false}),wild})
          console.log(JSON.stringify([D(34),D(45),D(18,'tree','tree'),a.interactCandidate(null)]))
        """)
        self.assertEqual([{'primary': 'interact', 'chip': 'challenge'}, {'primary': 'challenge', 'chip': 'interact'},
                          {'primary': 'challenge', 'chip': 'interact'}, None], r)

    def test_nearby_interaction_limits(self):
        r = self.run_node("""
          const near=f.withinInteraction
          console.log(JSON.stringify([
            near(37,'door'),near(38,'door'),near(34,'talk',true),near(35,'talk',true),
            near(33,'surface'),near(34,'surface'),near(51,'wild'),near(52,'wild'),
            f.pickInteract([],JSON.stringify({talk:1}))
          ]))
        """)
        self.assertEqual([True,False,True,False,True,False,True,False,None],r)

    def test_story_people_and_things_then_water_then_creatures(self):
        """The one order for the large key: first what one faces, then by class, never by distance."""
        r = self.run_node("""
          const up=(d,front=true)=>({d,front,reach:true,down:0,rate:0,reason:'',empty:false})
          const D=(kind,d,front,w,more={})=>a.decide({interact:a.interactCandidate({id:1,kind,d,front,...more}),wild:w}).primary
          console.log(JSON.stringify([
            ['talk','sign','spot','door','prop','glint','skill','fish'].map(k=>D(k,37,true,up(5))),
            D('talk',30,false,up(8)),D('talk',18,false,up(8)),D('fish',18,false,up(20)),D('tree',18,false,up(20)),
            D('talk',50,true,up(20),{far:true}),D('spot',30,true,up(8),{id:{play:'skip'},water:true}),
            D('tree',30,true,up(8)),D('rock',10,true,up(30))]))
        """)
        self.assertEqual([['interact']*8, 'challenge', 'interact', 'challenge', 'challenge', 'challenge', 'interact',
                          'challenge', 'interact'], r)

    def test_stopping_a_mount_beside_a_creature_starts_no_battle(self):
        r = self.run_node("""
          const up={d:12,front:true,reach:true,down:0,rate:40,reason:'',empty:false}, talk={act:'interact',d:20,tier:0,front:true}
          console.log(JSON.stringify([a.decide({wild:up,riding:'land'}),a.decide({wild:{...up,down:9},riding:'land'}),
            a.decide({wild:up,riding:'water'}),a.decide({wild:up,riding:'land',interact:talk}),a.decide({wild:up})]))
        """)
        self.assertEqual([[None, None], ['throw', None], [None, 'challenge'], ['interact', None],
                          ['challenge', 'throw']], [[k['primary'], k['chip']] for k in r])

    def test_things_before_trees_and_no_tree_twice(self):
        """Wool on a hedge has the key from every side, and a tree searched just now leaves it free."""
        r = self.run_node("""
          const url=%s, I=p=>import(url+p)
          const [W,C,n]=await Promise.all(['world.js','field/context.js','field/nearby.js'].map(I))
          W.initWorld({field:{tile:24,forms:{},zones:[{name:'x'}],rooms:[],looks:[{}],items:{},regionIds:[]},partners:[]},{})
          const rows=Array.from({length:12},(_,j)=>j===4?'......TTTT..........':'.'.repeat(20))
          W.enterRegion(0,{rows,gates:[],furniture:[]})
          const at=(x,y,face,scene)=>{
            C.setState({players:[{face,pos:[x,y],region:0},{pos:[0,0],region:1}],scene:{lines:[null,null],people:[],signs:[],routes:[],glints:[],trip:null,...scene}},0)
            n.promptNear(x,y)
            return n.interactPick && (n.interactPick.id.site || n.interactPick.kind)
          }
          const wool={trip:{spots:[{id:'wool',x:8,y:4,label:'w'}]}}
          console.log(JSON.stringify([at(204,134,4,wool),at(192,134,4,wool),at(222,134,2,wool),at(204,134,3,wool),
            at(204,134,4,{}),at(204,134,4,{spent:[[8,4],[7,4],[9,4]]})]))
        """ % json.dumps(WEB.as_uri()+'/'))
        self.assertEqual(['wool']*4+['tree', None], r)

    def test_work_of_several_presses_shows_how_many_are_left(self):
        """Rope, cage and stones take three presses each, and players thought the first two were lost."""
        r = self.run_node("""
          const url=%s, I=p=>import(url+p)
          const [W,C,n]=await Promise.all(['world.js','field/context.js','field/nearby.js'].map(I))
          W.initWorld({field:{tile:24,forms:{},zones:[{name:'x'}],rooms:[],looks:[{}],items:{},regionIds:[]},partners:[]},{})
          W.enterRegion(0,{rows:Array(12).fill('.'.repeat(20)),gates:[],furniture:[]})
          const at=spot=>{
            C.setState({players:[{face:4,pos:[204,134],region:0},{pos:[0,0],region:1}],scene:{lines:[null,null],people:[],signs:[],routes:[],glints:[],
              trip:{spots:[{id:'rope',x:8,y:4,name:'place',label:'rope',...spot}]}}},0)
            n.promptNear(204,134)
            return [n.interactPick.verb,n.interactPick.detail]
          }
          console.log(JSON.stringify([...[0,1,2,3].map(k=>at({verb:'cut',strokes:[k,3]})),at({verb:'cut'})]))
        """ % json.dumps(WEB.as_uri()+'/'))
        self.assertEqual(['○○○', '●○○', '●●○', '●●●'], [detail.split()[-1] for _, detail in r[:4]])
        self.assertEqual({'cut'}, {verb for verb, _ in r})
        self.assertNotIn('○', r[4][1])

    def test_a_button_nobody_has_read_yet_waits(self):
        """One thing took the place of another: a press just then was for the old one. A button that
        appears in an empty place answers at once, and so does whoever one walks to past the trees."""
        r = self.run_node("""
          let k=null; const at=(key,now,plain)=>{ k=a.follow(k,key,now,plain); return !!k && now-k.since<a.UNREAD }
          console.log(JSON.stringify([at('a',1000),at('a',1016),at('b',1033),at('b',1200),at('b',1400),
            at(null,1410),at('c',1500),at('c',1900),at(null,1950),at('d',2500),
            at('tree',2600,true),at('tree',3000,true),at('person',3010),at('tree',3020,true)]))
        """)
        self.assertEqual([False, False, True, True, False, False, True, False, False, False,
                          True, False, False, True], r)  # past a tree to somebody: at once

    def test_a_thing_is_offered_only_within_a_few_steps_of_its_place(self):
        """The large tree with two swings: below them and at the side, not from four cells away, not
        from behind and not through a wall."""
        r = self.run_node("""
          const n=await import(%s), p={id:'mead_swing',x:22,y:18,wide:[-2,1]}
          const solid=(i,j)=>j<=18&&j>=14&&i>=20&&i<=24, open=(i,j)=>!solid(i,j), fence=(i,j)=>open(i,j)&&j!==20
          const at=(o,i,j,face)=>!!n.playReach(o,i*24+12,j*24+12,face,p)
          console.log(JSON.stringify([at(open,20,19,4),at(open,23,20,4),at(open,24,19,2),at(open,19,18,6),
            at(open,16,19,6),at(open,22,23,4),at(open,26,19,2),at(open,22,13,0),at(fence,22,21,4)]))
        """ % json.dumps((WEB / 'field/nearby.js').as_uri()))
        self.assertEqual([True]*4+[False]*5, r)

    def test_half_steps_and_a_turn_of_the_head_keep_the_key(self):
        """Between two things the first one keeps the key while one shifts or turns a little, and also a
        few pixels beyond the reach of a newcomer."""
        r = self.run_node("""
          const url=%s, I=p=>import(url+p)
          const [W,C,n]=await Promise.all(['world.js','field/context.js','field/nearby.js'].map(I))
          W.initWorld({field:{tile:24,forms:{},zones:[{name:'x'}],rooms:[],looks:[{}],items:{},regionIds:[]},partners:[]},{})
          const rows=Array.from({length:12},()=>'.'.repeat(20))
          W.enterRegion(0,{rows,gates:[],furniture:[]})
          const spots=[{id:'push',x:9,y:5,label:'a'},{id:'road',x:9,y:4,label:'b'}], play=[{id:'orch_tub',x:8,y:4,verb:'v',name:'n'}]
          const at=(x,y,face,scene)=>{
            C.setState({players:[{face,pos:[x,y],region:0},{pos:[0,0],region:1}],scene:{lines:[null,null],people:[],signs:[],routes:[],glints:[],trip:null,...scene}},0)
            n.promptNear(x,y)
            return n.interactPick && (n.interactPick.id.site || n.interactPick.id.play)
          }
          const seen=new Set()
          for(let k=0;k<80;k++) seen.add(at(200+Math.sin(k*1.7)*5,124+Math.cos(k*2.3)*5,k%%7?6:5,{trip:{spots}}))
          const fresh=at(204,150,2,{}), walk=[]
          for(const y of [150,168,174,182]) walk.push(at(204,y,4,{play}))
          at(0,0,0,{})
          console.log(JSON.stringify([[...seen],fresh,walk,at(204,174,4,{play})]))
        """ % json.dumps(WEB.as_uri()+'/'))
        self.assertEqual([['road'], None, ['orch_tub', 'orch_tub', 'orch_tub', None], None], r)

    def test_the_key_is_the_friends_at_once_only_when_one_turns_to_them(self):
        """On an open map, both seats alike: the friend beside, and things or people a step out of reach. Whoever
        only stops for a moment on the way to those does not get the friend."""
        r = self.run_node("""
          const url=%s, I=p=>import(url+p)
          const [W,C,n,m]=await Promise.all(['world.js','field/context.js','field/nearby.js','field/mate.js'].map(I))
          W.initWorld({field:{tile:24,forms:{},zones:[{name:'x'}],rooms:[],looks:[{}],items:{},regionIds:[]},partners:[]},{})
          const rows=Array.from({length:12},()=>'.'.repeat(20)), out=[]; let t=1e6
          W.enterRegion(0,{rows,gates:[],furniture:[]})
          const who=(i,j)=>({people:[[7,'x',3,i,j,0,0,false]]}), tub={play:[{id:'orch_tub',x:8,y:4,verb:'v',name:'n'}]}
          for(const still of [1200,1800]) for(const seat of [0,1]) {
            const at=(y,face,scene={},side=40)=>{
              const x=204, mine={face,pos:[x,y],region:0}, other={face:0,pos:[x+side,y],region:0}
              C.setState({players:seat?[other,mine]:[mine,other],scene:{lines:[null,null],people:[],signs:[],routes:[],glints:[],trip:null,...scene}},seat)
              n.promptNear(x,y)
              const r=a.decide({interact:a.interactCandidate(n.interactPick)})
              const o={b:{near:true},me:seat,name:'x',facing:n.facingTarget(face,side,0),around:n.crowded}
              m.pickMate({},{...o,moving:true},t+=1e5); m.pickMate(r,o,t+=still)
              return r.primary
            }
            out.push([at(150,6),at(150,2),at(150,0),at(150,6,who(8,4)),at(190,4,tub),at(190,6,tub),
              at(150,6,who(10,5),30),at(150,6,who(10,6))])
          }
          console.log(JSON.stringify(out))
        """ % json.dumps(WEB.as_uri()+'/'))
        # (somebody two steps straight ahead is already offered a talk)
        self.assertEqual(['mate', None, None, None, None, 'mate', 'interact', 'interact'], r[0])
        self.assertEqual(r[0], r[1])
        self.assertEqual([['mate']*6+['interact']*2]*2, r[2:])

    def test_somebody_straight_ahead_comes_before_nothing(self):
        """Two steps away the button already talks, but whatever is in reach still wins."""
        r = self.run_node("""
          const n=await import(%s), far=[{d:48,id:{site:'kid'},talk:true,front:true}]
          const near=[{d:20,id:3,talk:false,front:false}]
          console.log(JSON.stringify([
            f.withinInteraction(48,'somebody'),f.withinInteraction(57,'somebody'),f.withinInteraction(48,'somebody',false,false),
            n.pickNear([],far).id,n.pickNear(near,far).id,n.pickNear([],[])
          ]))
        """ % json.dumps((WEB / 'field/nearby.js').as_uri()))
        self.assertEqual([True, False, False, {'site': 'kid'}, 3, None], r)

    def test_right_beside_a_creature_of_the_story_the_bench_waits(self):
        r = self.run_node("""
          const n=await import(%s), bench=o=>({id:{play:'bench'},d:24,front:true,...o})
          const near=(d,o,id={site:'lamplight'})=>n.pickNear(n.yieldToStory([bench(o),{id,d,talk:true,live:true,front:false}]),[]).id
          console.log(JSON.stringify([near(24),near(24,{exact:true}),near(48),near(24,{},{talk:3})]))
        """ % json.dumps((WEB / 'field/nearby.js').as_uri()))
        self.assertEqual([{'site': 'lamplight'}, {'play': 'bench'}, {'play': 'bench'}, {'play': 'bench'}], r)

    def test_a_creature_in_reach_comes_before_somebody_out_of_reach(self):
        r = self.run_node("""
          const n=await import(%s), who=far=>a.interactCandidate({id:{site:'kid'},kind:'spot',d:48,front:true,far})
          const wild=(d,reach,front=true)=>({d,front,reach,down:0,rate:reach?40:0,reason:'',empty:false})
          const main=(far,w)=>a.decide({interact:who(far),wild:w}).primary
          const scene={cast:{x:{at:[50,0]}}}
          console.log(JSON.stringify([main(true,wild(50,true)),main(true,wild(31,true,false)),main(true,wild(90,false)),main(true,null),
            n.watching(scene,0,0),n.watching(scene,-60,0),n.watching({...scene,home:1},0,0),n.watching(null,0,0)]))
        """ % json.dumps((WEB / 'field/nearby.js').as_uri()))
        self.assertEqual(['challenge', 'challenge', 'interact', 'interact', True, False, False, False], r)

    def test_the_thing_one_faces_comes_before_the_friend(self):
        """Two steps from the lamb's nest the button offers the nest; with one's back to it, or with a
        wall in between, the friend. The server walks up to the thing."""
        r = self.run_node("""
          const W=await import(%s), C=await import(%s), n=await import(%s), m=await import(%s)
          W.initWorld({field:{tile:24,forms:{},zones:[],rooms:[],looks:[],items:{}},partners:[]},{})
          let t=0
          const main=(row,face,wall)=>{
            const rows=['#######','#.....#',wall?'#####.#':'#.....#','#.....#','#.....#','#######']
            W.enterRegion(0,{item:'x',rows,inspect:[5,4],gates:[],furniture:[['小羊的窝',2,1,1,1,'']]})
            C.setState({players:[{face,pos:[60,row*24+12]},{pos:[84,row*24+12]}],scene:{lines:[null,null],people:[],signs:[],routes:[],glints:[],trip:null}},0)
            n.promptNear(60,row*24+12)
            const r=a.decide({interact:a.interactCandidate(n.interactPick),wild:null})
            m.pickMate(r,{b:{near:true},me:0,name:'小薇'},t+=1e6)
            return [r.primary,n.interactPick?.id??null]
          }
          console.log(JSON.stringify([main(2,4),main(3,4),main(3,0),main(4,4),main(3,4,true)]))
        """ % tuple(json.dumps((WEB / p).as_uri()) for p in ('world.js', 'field/context.js', 'field/nearby.js', 'field/mate.js')))
        nest = ['interact', {'prop': 0}]
        self.assertEqual([nest, nest, ['mate', None], ['mate', None], ['mate', None]], r)

    def test_full_hands_have_no_buttons(self):
        r = self.run_node("""
          const W=await import(%s), C=await import(%s), n=await import(%s)
          W.initWorld({field:{tile:24,forms:{},zones:[],rooms:[],looks:[],items:{}},partners:[]},{})
          W.enterRegion(0,{item:'x',rows:['#####','#...#','#...#','#...#','#####'],inspect:[3,3],gates:[],furniture:[['小羊的窝',2,1,1,1,'']]})
          const pick=hands=>{
            C.setState({players:[{face:4,pos:[60,60]},{pos:[84,60]}],scene:{lines:[null,null],people:[],signs:[],routes:[],glints:[],trip:{hands,spots:[]}}},0)
            n.promptNear(60,60)
            return [n.interactPick?.id??null,n.interact??null]
          }
          console.log(JSON.stringify([pick(false),pick(true)]))
        """ % tuple(json.dumps((WEB / p).as_uri()) for p in ('world.js', 'field/context.js', 'field/nearby.js')))
        self.assertEqual([[{'prop': 0}, {'prop': 0}], [None, None]], r)

    def test_the_friend_on_the_way_to_a_thing_comes_first(self):
        r = self.run_node("""
          const n=await import(%s)
          console.log(JSON.stringify([n.between([60,80],60,100,60,50),n.between([84,80],60,100,60,50),n.between([60,120],60,100,60,50),n.between([60,30],60,100,60,50)]))
        """ % json.dumps((WEB / 'field/nearby.js').as_uri()))
        self.assertEqual([True, False, False, False], r)

    def test_nobody_is_called_through_a_fence(self):
        r = self.run_node("""
          const n=await import(%s), open=(rows)=>(i,j)=>rows[j]?.[i]==='.'
          console.log(JSON.stringify([
            n.straight(open(['.','.','T']),12,12,[0,2]),       // the last cell is the person's own
            n.straight(open(['.','F','.']),12,12,[0,2]),
            n.straight(open(['.','.','T']),12,12,[0,2],true)]))
        """ % json.dumps((WEB / 'field/nearby.js').as_uri()))
        self.assertEqual([True, False, False], r)

    def test_two_can_do_something_side_by_side(self):
        """The thing is at (5,4), people stand at (5,5): beside the other one or a step back the
        button still offers it and not the friend."""
        r = self.run_node("""
          const n=await import(%s), open=(i,j)=>j!==4 && j!==7, p={x:5,y:4}, swing={x:5,y:4,wide:[-2,1]}
          const at=(i,j,face,q=p)=>n.playReach(open,i*24+12,j*24+12,face,q)
          console.log(JSON.stringify([at(5,5,4),at(6,5,2),at(6,5,0),at(5,6,0),at(3,6,0,swing),at(8,5,2),at(5,8,4)].map(q=>q&&[q.at,q.front])))
        """ % json.dumps((WEB / 'field/nearby.js').as_uri()))
        self.assertEqual([[[5, 4], True], [[5, 4], True], [[5, 4], True], [[5, 4], True], [[3, 4], True],
                          None, None], r)

    def test_no_creature_is_within_reach_of_an_empty_spot(self):
        # Tapping empty ground asks for this, and has to go on and walk there.
        r = self.run_node("""
          const near=await import(%s)
          console.log(JSON.stringify(near.reachableWild(undefined,0,0)))
        """ % json.dumps((WEB / 'field/nearby.js').as_uri()))
        self.assertIs(False, r)

    def test_things_behind_you_only_count_when_touching(self):
        r = self.run_node("""
          const near=f.withinInteraction, rows=['.....','.TTT.','.TTT.','.TTT.','.....','TTTTT','TTTTT','TTTTT']
          const open=(i,j)=>'.=+,'.includes(rows[j]?.[i]??'T')
          console.log(JSON.stringify([
            near(25,'talk',false,false),near(26,'talk',false,false),near(37,'wild',false,false),near(38,'wild',false,false),
            f.standOff(open,0,0),f.standOff(open,1,2),f.standOff(open,2,2),f.standOff(open,2,7)
          ]))
        """)
        # Things of one cell need no extra room, things of three cells give one cell from their
        # centre, and those with no free cell around give none (nobody can get there).
        self.assertEqual([True,False,True,False,0,0,24,0],r)

    def test_facing_priority(self):
        r = self.run_node("""
          const F=f.facingTarget
          const back={id:'back',d:10,talk:true,front:false}
          const front={id:'front',d:42,front:true}
          const nearWild={act:'challenge',d:12,tier:2,front:false}
          const ahead={act:'interact',d:42,tier:1,front:true}
          console.log(JSON.stringify([
            F(0,0,24),F(2,-24,0),F(4,0,-24),F(6,24,0),
            F(0,0,-24),F(2,24,0),F(4,24,0),
            f.pickInteract([back,front],JSON.stringify('back')).id,
            a.pickAction([nearWild,ahead],'challenge').primary,
            a.pickAction([{...nearWild,front:true},{...ahead,front:false}],'interact').primary
          ]))
        """)
        self.assertEqual([True,True,True,True,False,False,False,
                          'front','interact','challenge'], r)

    def test_interact_target_is_sticky(self):
        r = self.run_node("""
          const A={d:30,id:{talk:1},talk:true}, B={d:27,id:{talk:2},talk:true}, C={d:10,id:{talk:3},talk:true}
          console.log(JSON.stringify([
            f.pickInteract([A,B]).id, f.pickInteract([A,B],JSON.stringify({talk:1})).id,
            f.pickInteract([A,C],JSON.stringify({talk:1})).id, f.pickInteract([B],JSON.stringify({talk:1})).id, f.KEEP_INTERACT]))
        """)
        self.assertEqual({'talk': 2}, r[0])  # no last target: the nearest
        self.assertEqual({'talk': 1}, r[1])  # the last target is only a little farther: keep it
        self.assertEqual({'talk': 3}, r[2])  # much farther: change
        self.assertEqual({'talk': 2}, r[3])  # the last target is gone: change
        self.assertEqual(10, r[4])

    def test_alone_and_counter(self):
        r = self.run_node(self.PRELUDE + """
          out([P([talk(40),wild(10,{alone:true})]), P([wild(10,{alone:true})]),
               P([talk(30)],null,'near'), P([talk(30)],null,'far'), P([],null,'far'), P([],null,'near')])
        """)
        # a distant partner does not take the second key
        self.assertEqual({'primary': 'interact', 'chip': None}, r[0])
        # only shown, in grey, when nothing else is nearby
        self.assertEqual({'primary': 'challenge', 'chip': None}, r[1])
        # in front of the counter, buying is the main key
        self.assertEqual({'primary': 'counter', 'chip': 'interact'}, r[2])
        # not shown any more after leaving the counter
        self.assertEqual({'primary': 'interact', 'chip': None}, r[3])
        # the hint of the counter is removed from afar
        self.assertEqual({'primary': None, 'chip': None}, r[4])
        self.assertEqual({'primary': 'counter', 'chip': None}, r[5])

    def test_focus_mapping(self):
        r = self.run_node("""
          const k=kind=>({kind}), F=a.focusFor, C=a.FOCUS_COLORS
          console.log(JSON.stringify([
            F('interact',k('talk')), F('interact',k('sign')), F('interact',k('tree')), F('interact',k('rock')),
            F('interact',k('fish')), F('interact',k('door')), F('interact',k('spot')), F('interact',k('skill')),
            F('challenge'), F('throw'), F('duel'), F('counter'), F(null), F('interact',null), C,
            Object.keys(a.OFFER_KINDS).every(n=>a.OFFER_KINDS[n].shape && C[a.OFFER_KINDS[n].color])]))
        """)
        C = r[14]
        self.assertEqual({'shape': 'person', 'color': C['talk']}, r[0])
        # signposts use a thin ring on the ground
        self.assertEqual({'shape': 'tile', 'color': C['talk']}, r[1])
        # trees and rocks use a thin ring on the ground
        self.assertEqual({'shape': 'prop', 'color': C['item']}, r[2])
        self.assertEqual('prop', r[3]['shape'])
        self.assertEqual('tile', r[4]['shape'])  # fishing spot: the water cell
        self.assertEqual('tile', r[5]['shape'])
        self.assertEqual('ring', r[6]['shape'])
        self.assertEqual('obstacle', r[7]['shape'])
        self.assertEqual({'shape': 'wild', 'color': C['battle']}, r[8])
        self.assertEqual({'shape': 'wild', 'color': C['throw']}, r[9])
        self.assertEqual({'shape': 'partner', 'color': C['duel']}, r[10])
        # a thin ring in front of the counter
        self.assertEqual({'shape': 'desk', 'color': C['item']}, r[11])
        self.assertIsNone(r[12])
        self.assertIsNone(r[13])
        self.assertNotEqual(C['battle'], C['throw'])
        self.assertTrue(r[15])

    def test_the_name_of_no_thing_to_do_is_cut_off(self):
        import re
        from activities.map_play import SPOTS
        english = {}
        for file in (Path(__file__).parents[1]/'i18n/en').glob('*.po'):
            english.update(re.findall(r'^msgid "(.+)"\nmsgstr "(.+)"$', file.read_text(), re.M))
        from world.regions import ROOMS
        names = sorted({s['name'] for s in SPOTS.values()} | {r[4] for r in ROOMS})  # and the doors
        self.assertFalse([n for n in names if n not in english])
        got = self.run_node('console.log(JSON.stringify(%s.map(n=>a.overhead("F","Look",n))))'
                            % json.dumps([english[n] for n in names]))
        self.assertFalse([n for n, text in zip(names, got) if english[n] not in text], 'too long to be shown')

    def test_joining_a_battle_takes_the_large_key(self):
        r = self.run_node('''
          const by=(r,asked)=>{ a.joinFirst(r,asked); return [r.primary,r.chip,r.extra??null] }
          console.log(JSON.stringify([by({primary:'interact',chip:'throw'},true),by({primary:null,chip:null},true),
            by({primary:'interact',chip:null},true),by({primary:'interact',chip:'throw'},false),
            by({primary:null,chip:'throw'},true),by({primary:'interact',chip:'challenge'},true),
            by({primary:'throw',chip:'interact'},true),by({primary:'throw',chip:null},true)]))''')
        self.assertEqual([['join', 'throw', 'interact'], ['join', None, None], ['join', 'interact', None],
                          ['interact', 'throw', None], ['join', 'throw', None],
                          ['join', 'interact', 'challenge'], ['throw', 'join', 'interact'], ['throw', 'join', None]], r)
        # One source for the words: the hint above the head is read from the button.
        dock = (WEB / 'field/action_dock.js').read_text(encoding='utf-8')
        self.assertIn("join:'joinWild'", dock)
        self.assertIn("setLabel($('joinWild'),'duel',tr('一起打')", dock)
        self.assertNotIn('wildJoinBar', ''.join(p.read_text(encoding='utf-8') for p in [WEB / 'field.js', *WEB.glob('css/*.css')]))

    def test_the_negatives_have_the_key_while_the_journal_sends_them_there(self):
        """In the photo studio the shop had the key on that spot, and nobody found what Ampharos waits for."""
        source = (WEB / 'field/action_dock.js').read_text(encoding='utf-8')
        line = next(row for row in source.splitlines() if row.startswith('export const deskFirst'))
        run = subprocess.run(['node', '-e', 'const deskNear=true, interactPick={kind:"inspect"};'+line.replace('export ', '')
                              + ';console.log(JSON.stringify([{counter:1},{counter:1,trip:{lamp:{at:[[4,7]]}}},{counter:1,trip:{lamp:{item:"x"}}}].map(deskFirst)))'],
                             capture_output=True, text=True, timeout=30)
        self.assertEqual('[true,false,true]', run.stdout.strip(), run.stderr)

    def test_the_last_press_on_a_result_opens_no_menu(self):
        """One press more on "continue" opened "together with the friend" over the talk after the gym."""
        source = (WEB / 'field/action_dock.js').read_text(encoding='utf-8')
        code = source[source.index('export function pressNow'):source.index('// Before any click in the dock')].replace('export ', '')
        run = subprocess.run(['node', '-e', """
          const actions={JOIN_AFTER:500,UNREAD:350}, AFTER_RESULT=%s, careful=()=>false
          let extraAt=0, joinAt=0, fell=null, coveredAt=1000, resultAt=1000, large={since:0}, mateNow={}
          %s
          const got=[pressNow('primary','mateButton',2500),pressNow('primary','mateButton',3100),pressNow('primary','inspectPlace',2500)]
          mateNow={offer:3}; got.push(pressNow('primary','mateButton',2500))
          console.log(JSON.stringify(got))""" % (re.search(r'AFTER_RESULT=(\d+)', source)[1], code)], capture_output=True, text=True, timeout=60)
        self.assertEqual(['rests', 'works', 'works', 'works'], json.loads(run.stdout or 'null'), run.stderr[-500:])

    def test_what_is_too_hard_is_said_in_a_word(self):
        r = subprocess.run(['node', '--input-type=module', '-e', '''
          globalThis.document={documentElement:{lang:'zh'}}
          const s=await import(%s)
          console.log(JSON.stringify([s.label({who:'小火龙',move:'居合斩',kind:'cut'}),...['cut','smash','strength'].map(kind=>s.label({who:'',kind}))]))'''
          % json.dumps((WEB / 'skills.js').as_uri())], capture_output=True, text=True, timeout=60)
        self.assertEqual(['让小火龙用居合斩', '砍不断', '敲不碎', '推不动'], json.loads(r.stdout or r.stderr))

    def test_overhead_prompt_has_two_parts(self):
        r = self.run_node('''
          const drawn=[], c={measureText:s=>({width:s.length*8}),beginPath(){},fill(){},roundRect(x,y,w){drawn.push(['box',x,w])},fillText(s,x){drawn.push([s,x,this.fillStyle])}}
          const text=a.overhead('F','进门','旧校舍')
          a.drawOverhead(c,text,100,50,'#ffe58a',9)
          console.log(JSON.stringify([text,a.overhead('A','投球'),a.overhead('A','好像需要力气很大的伙伴'),a.overhead('A','查看','邀请暴鲤龙一起同行去很远的地方旅行'),a.overhead('A','Look at','the old windmill on the hill'),drawn]))''')
        self.assertEqual(['F 进门\n旧校舍', 'A 投球'], r[:2])
        # never cut off: what would be too long is only on the button
        self.assertEqual(['A 好像需要力气很大的伙伴', 'A 查看', 'A Look at\nthe old windmill on the hill'], r[2:5])
        box, detail, main = r[5]
        self.assertEqual(('旧校舍', 'F 进门'), (detail[0], main[0]))
        self.assertGreater(detail[1], main[1] + len(main[0])*8 + 4)  # a gap between the two parts
        self.assertNotEqual(detail[2], main[2])
        self.assertAlmostEqual(100, box[1] + box[2]/2)  # the whole row stays centred above the head

    def test_wild_outline_matches_difficulty(self):
        r = self.run_node("""
          const grades=['weak','medium','strong']
          console.log(JSON.stringify(grades.map(grade=>[
            a.focusFor('challenge',null,grade).color,
            a.focusFor('throw',null,grade).color,
            a.DIFFICULTY_COLORS[grade]
          ])))
        """)
        self.assertEqual([['#91d397']*3,['#f8ce76']*3,['#f39b8c']*3],r)

    def test_member_stats_follow_progression_and_raw_form_values(self):
        r=self.run_node("""
          const data={formStats:{wartortle:[229.6,11.99,14.17]},
            statGrowth:{step:.02,until:10,late_step:.015,max_bonus:.48}}
          const levels=[1,5,10,20,30]
          console.log(JSON.stringify(levels.map(level=>f.memberStats({form:'wartortle',level},data))))
        """)
        self.assertEqual([[230,12,14],[248,13,15],[271,14,17],[305,16,19],[340,18,21]],r)

    PAGE = """
      const p=await import(%s)
      const el=(id,y,o={})=>({id,textContent:id,classList:{contains:c=>c==='gold'&&!!o.gold},
        closest:s=>o.tab&&s.includes('.tripTabs')?{}:null,
        matches:s=>s==='.tripTabs > .gold'?!!(o.tab&&o.gold):s.includes('[data-buy]')&&!!o.buy,
        getBoundingClientRect:()=>({left:0,right:100,width:100,top:y,bottom:y+20,height:20})})
    """ % json.dumps((WEB / 'pad.js').as_uri())

    def test_a_page_with_only_the_way_out_focuses_its_open_tab(self):
        """When "back" is the only thing to select in the journal, the cursor stays on the open
        page, so pressing A right after opening does not close it.
        """
        r = self.run_node(self.PAGE + """
          const back=el('closeSheet',200), open=el('nextPage',0,{tab:1,gold:1}), other=el('localPage',0,{tab:1})
          console.log(JSON.stringify([p.preferred([other,open,back]).id,p.preferred([open,el('row',50),back]).id,
            p.preferred([el('buy',50,{buy:1,gold:1}),back]).id]))""")
        # the shop starts on "back": presses left over from the talk must not pay for anything
        self.assertEqual(['nextPage', 'row', 'closeSheet'], r)

    def test_down_from_the_way_out_wraps_to_the_first_item(self):
        r = self.run_node(self.PAGE + """
          const back=el('closeSheet',200), tab=el('nextPage',0,{tab:1}), buy=el('buy',50,{buy:1}), list=[tab,buy,back]
          console.log(JSON.stringify([p.step(list,back,'down').id,p.step(list,back,'up').id,p.step([back],back,'down')]))""")
        self.assertEqual(['buy', 'buy', None], r)


class Wiring(unittest.TestCase):
    """The old key in the top right corner is gone: all action buttons are in the bottom right
    area, with A and X of a pad on the main and second key.
    """

    def test_buttons_live_in_the_dock(self):
        src = (WEB / 'field.js').read_text(encoding='utf-8')
        dock = src[src.index('id="actionDock"'):src.index('</section>', src.index('id="actionDock"'))]
        for path in [WEB / 'field.js', *(WEB / 'field').glob('*.js')]:
            self.assertNotIn('acceptAct', path.read_text(encoding='utf-8'), path.name)
        for name in ('inspectPlace', 'counter', 'peerDuel', 'challenge', 'throwBall', 'sneak'):
            self.assertIn('id="%s"' % name, dock)
        css = ''.join(p.read_text(encoding='utf-8') for p in [WEB / 'style.css', *(WEB / 'css').glob('*.css')])
        self.assertNotIn('#inspectPlace {', css)
        self.assertNotIn('#counter {', css)

    def test_pad_and_keys(self):
        game = ''.join((WEB / 'game' / f).read_text(encoding='utf-8') for f in ('controller.js', 'keyboard.js'))
        pad = game[game.index('const PAD_KEYS'):game.index(']\n', game.index("['L3'"))]
        # A never accepts an invitation
        self.assertIn("['A', ['reel', 'joinWild', 'joinTown', 'primary', 'go', 'ok']]", pad)
        self.assertIn("['X', ['reel', 'chip']]", pad)
        # What a friend's battle pushed off the small key: the key that also says no to the friend, who comes first.
        self.assertIn("['B', ['declineTrip', 'passTown', 'extra']]", pad)
        self.assertIn("tapIf('declineTrip') || tapIf('passTown') || tapIf('extra')", game)
        self.assertIn("k === 'g' && $('actionDock')", game)
        self.assertIn("['Y', ['journalQuick']]", pad)
        # An invitation has its own key: the journal key accepted it when the question came just before the press.
        self.assertIn("['RT', ['acceptTrip']]", pad)
        self.assertIn("k === 'f' ? 'chip' : 'primary'", game)
        y_actions = "tapIf('journalQuick')"
        self.assertIn("acceptTrip = () => field.answerable() && tapIf('acceptTrip')", game)
        self.assertIn("if (k === 'y') " + y_actions, game)
        self.assertIn("if (e.y) " + y_actions, game)
        self.assertNotIn("tapIf('acceptTrip') || tapIf('primary')", game)
        # The little train and the activities in town take the keys, but an invitation can still
        # be accepted.
        self.assertIn("if (k === 'c' && !e.repeat && acceptTrip())", game)
        self.assertIn("if (e.rt && acceptTrip()) return", game)


if __name__ == '__main__':
    unittest.main()
