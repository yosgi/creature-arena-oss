"""One picture for both trainers (couch): its two halves are drawn one after the other by the cameras
of the seats, so whatever stands on the line between them has to look the same in both. Compares
every stroke of the two halves on every map, and the rule of whom somebody looks at."""
import json
import subprocess
import unittest

from picture import WEB, draw, game
from world.places import SPOTS
from world.regions import OUTDOORS, REGION_IDS

# All that is drawn of one camera: strokes([a, b]) gives, for each half, a list of 'what it is'.
STROKES = """
globalThis.Path2D=class{constructor(){return new Proxy({},{get:()=>none})}}
const drawn=[], word=a=>typeof a==='number'?Math.round(a*100)/100:typeof a==='string'?a:Array.isArray(a)?a.map(word):a&&typeof a==='object'?'o':a
const note=(k,a)=>{drawn.push(k+JSON.stringify(a.map(word)))}
for(const k of ['hero','sprite','rect','oval','line','glow'])art[k]=(...a)=>note(k,a)
const plain=canvas()
const pen=new Proxy({},{get:(o,k)=>k in o?o[k]:['measureText','canvas','getImageData','createImageData','getTransform'].includes(k)||/^create/.test(k)?plain[k]:(...a)=>note(k,a),
  set:(o,k,v)=>{o[k]=v;return true}})
const strokes=(at,cam={},frames=2)=>{
  let out
  const states=[0,1].map(me=>({me,s:{...D.view[me],players:D.view[me].players.map((p,i)=>({...p,pos:at[i]}))}}))
  for(let n=0;n<frames;n++){now+=1/60;W.frame(now,states)
    out=states.map(({s,me})=>{drawn.length=0
      W.drawView(pen,s,me,450,270,now,{split:true,clip:me===1,defer:true,pts:at,tags:['1P','2P'],prompts:['F 看看','K 看看'],focus:[null,null],...cam})
      return drawn.slice()})}
  return out}
const apart=(p,q)=>{const left=[...q], out=[];for(const x of p){const n=left.indexOf(x);if(n<0)out.push(x);else left.splice(n,1)}return [...out,...left]}
// Pictures that are only painted when they first come into view give strokes in one half alone, but
// never in several frames in a row.
const lasting=at=>{let odd=[];for(let n=0;n<12;n++){odd=apart(...strokes(at,{},n?1:2));if(!odd.length)break}return odd}
"""


def every_place(data):
    """Shows also what a new game does not have yet: every place of the stories on this map."""
    for view in data['view']:
        spots = view['scene']['trip']['spots']
        known = {s['id'] for s in spots}
        spots += json.loads(json.dumps([dict(s, id=k, done=False) for k, s in SPOTS.items()
                                        if s['z'] == data['z'] and k not in known]))


class SamePicture(unittest.TestCase):
    def test_whatever_stands_between_two_trainers_is_drawn_alike_in_both_halves(self):
        for zone in range(OUTDOORS):
            g = game(REGION_IDS[zone], ((3, 3), (3, 3)))
            got = draw(g, STROKES+"""
              const places=[...D.view[0].scene.trip.spots.map(q=>[q.id,q.x*24+12,q.y*24+12]),
                ...(D.view[0].scene.people||[]).map(q=>['person '+q[0],q[3]*24+12,q[4]*24+12]),...D.view[0].scene.wild.slice(0,4).map(q=>['wild '+q[1],q[2],q[3]])]
              const bad=[]
              for(const [id,x,y] of places) for(const [du,dv] of [[30,4],[8,26],[50,-14]]) {
                now+=1; const odd=lasting([[x-du,y-dv],[x+du,y+dv]])
                if(odd.length)bad.push([id,du,odd.slice(0,4)])}
              out([places.length,bad.slice(0,6),bad.length])""", every_place)
            with self.subTest(zone=REGION_IDS[zone], places=got[0]):
                self.assertEqual([[], 0], got[1:])

    def test_a_scene_that_goes_on_looks_alike_in_both_halves(self):
        """A stroller beside somebody of the scene fades by the clock, not by the number of halves; the
        letter bird, the child with its hands and the view that goes along are the same in both. The scene
        goes three times: a picture painted when first needed differs once, a fault every time."""
        got = draw(game('ranch', ((3, 3), (3, 3))), STROKES.replace(
            'set:(o,k,v)=>{o[k]=v;', "set:(o,k,v)=>{o[k]=v;if(k==='globalAlpha')drawn.push('alpha '+v.toFixed(3));")+"""
          const [x,y]=[1032,420], at=[[x-30,y+20],[x+30,y+26]]; let bad=null
          for(const v of D.view){v.scene.wild=[[901,'pidgey',x+8,y+2,4,0,0,0,0,'',0,0,0,1,0,0,0,0]]; v.scene.trip.spots=[]; v.scene.people=[]}
          for(let pass=0;pass<3;pass++){ const T=now, before=bad; bad=[]
          for(let i=0;i<240;i++){
            const on=i>10&&i<200
            for(const v of D.view){const t=v.scene.trip
              t.eggs=on?{scene:{id:1,cast:{kid:{at:[x-12,y],face:i%4*2,look:3,walk:0}},says:[],sounds:[],home:0},props:[['letter_bird.letter',42,17,'hand']]}:{}
              t.ranch.t=T+i/60; t.ranch.acts=on&&i>60?{bird:{at:T+1,spot:[x+12,y],form:'pidgeot',seat:0}}:{}}
            const odd=apart(...strokes(at,{},1)); if(odd.length&&(!before||before.some(b=>b[0]===i)))bad.push([i,odd.length,odd.slice(0,4)])}}
          out(bad.slice(0,8))""")
        self.assertEqual([], got)

    def test_two_halves_that_have_parted_look_where_their_own_trainer_looks(self):
        got = draw(game('ranch', ((3, 3), (3, 3))), STROKES+"""
          const [x,y]=[1032,420], T=now, views=[]
          for(const v of D.view){v.scene.wild=[]; v.scene.trip.spots=[]; v.scene.people=[]}
          for(const far of [40,500]){ const at=[[x-30,y+20],[x-30+far,y+20+far]]
            for(let i=0;i<330;i++){
              for(const v of D.view){const t=v.scene.trip
                t.eggs={scene:{id:far,cast:{kid:{at:[x-12,y],face:6,look:3,walk:0}},says:[],sounds:[],home:0}}
                t.ranch.t=now; t.ranch.acts=i>20?{bird:{at:(t.start=i===21?now:t.start),spot:[x+12,y],form:'pidgeot',seat:0}}:{}}
              strokes(at,{},1)}
            views.push([0,1].map(me=>{const v=W.viewOf(me);return [Math.round(v.x),Math.round(v.y)]})); now+=30 }
          out(views)""")
        (near, mate), (own, other) = got
        self.assertEqual(near, mate)
        self.assertLess(abs(own[1]-near[1]), 40)  # up in the clouds with the bird, as when both watched
        self.assertGreater(other[1], own[1]+250)  # while the friend's half stays with the friend

    def test_somebody_who_is_talked_to_keeps_looking_at_that_trainer(self):
        # A resident between the two; the second trainer, further away, is the one in a talk.
        got = draw(game('maple_bridge', ((3, 3), (3, 3))), STROKES+"""
          const at=[[612-24,424],[612+40,424]], faces=cam=>{now+=1;return strokes(at,cam,6).map(q=>q.filter(x=>/^hero\\[3,6\\d\\d/.test(x)).map(x=>JSON.parse(x.slice(4))[3]))}
          for(const v of D.view)v.scene.people=[['r1','某人',3,25,17,'',0,0]]
          for(const v of D.view)v.scene.trip.spots=[]
          const talk={who:'某人',look:3,kind:'person',since:0,text:'x'}
          out([faces(),faces({talks:[null,talk],talkers:{1:talk}})])""")
        west, east = 2, 6
        self.assertEqual([[[west], [west]], [[east], [east]]], got)


class Watcher(unittest.TestCase):
    def ask(self, body):
        script = "const W=await import(%s);const out=v=>console.log(JSON.stringify(v));" % json.dumps(
            (WEB/'world/watcher.js').as_uri())+body
        run = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, check=True)
        return json.loads(run.stdout)

    def test_a_head_does_not_flicker_between_two_who_are_equally_near(self):
        turns, far = self.ask("""
          let last, turns=0
          const look=(a,b,t)=>{const seats=[0,1].map(me=>{W.watch([a,b],me,{joined:true,t});return W.seatFor(100,100)})
            if(seats[0]!==seats[1])throw Error('two answers'); return seats[0]}
          for(let n=0;n<600;n++){const s=look([70+Math.sin(n)*5,100],[130+Math.cos(n*1.7)*5,100],n);if(last!==undefined&&s!==last)turns++;last=s}
          out([turns,[look([20,100],[130,100],700),look([70,100],[180,100],701)]])""")
        self.assertEqual(0, turns)
        self.assertEqual([1, 0], far)

    def test_somebody_in_reach_is_noticed_although_the_other_one_is_watched(self):
        # The first trainer was nearest and is held; now both are as far, but only the second in reach.
        self.assertEqual([[2, 2], [6, 6], [[139, 100]]*2, None], self.ask("""
          const at=(a,b,t,ask)=>[0,1].map(me=>{W.watch([a,b],me,{joined:true,t});return ask()})
          const near=at([61,100],[150,100],1,()=>W.faceNear(100,100,40))
          const other=at([59,100],[139,100],2,()=>W.faceNear(100,100,40))
          out([near,other,at([59,100],[139,100],3,()=>W.nearBy([],100,100,40)),at([59,100],[141,100],4,()=>W.nearBy([],100,100,40))[1]])"""))

    def test_two_separate_pictures_each_look_at_their_own_trainer(self):
        self.assertEqual([0, 1, 1], self.ask("""
          const who=(points,me,joined)=>{W.watch(points,me,{joined,t:Math.random()});return W.seatFor(100,100)}
          out([who([[0,0],[90,90]],0,false),who([[90,90],[0,0]],1,false),who([null,[0,0]],1,true)])"""))
