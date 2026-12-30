"""The couch picture while two trainers walk about at random and the story turns the cameras: as long as it is
one picture both halves show the same place, with 1P on the left."""
import unittest

from picture import draw, game

WALK = """
const {createSides}=await import(url+'world/couch_sides.js')
// Only the cameras count: a view ends where it would begin to paint.
const ready=new Error('the cameras are known'), paper=new Proxy({},{get:(o,k)=>k==='save'?()=>{throw ready}:none,set:()=>true})
const chance=seed=>{let n=seed;return()=>{n=(n*1103515245+12345)%2147483648;return n/2147483648}}
const HOME=[960,640], REACH=210, res=[]
for(const [w,h] of [[450,253],[360,270]]) for(let seed=1;seed<=8;seed++) {
  now+=30
  const dice=chance(seed*7919), side=createSides(), at=[[HOME[0]-20,HOME[1]],[HOME[0]+20,HOME[1]]], go=[[0,0],[0,0]]
  const r={w,seed,frames:0,whole:0,led:0,torn:0,swaps:0,wrong:0,late:0,hasty:0}
  let right=null, opened=-9, whole=0, was=false, one=false, run=null, called=[]
  for(let n=0;n<60*70;n++) {
    now+=1/60
    for(const i of [0,1]) {
      if(dice()<.02) { const a=dice()*2*Math.PI, fast=dice()<.25?0:1.8+dice()*1.2; go[i]=[Math.cos(a)*fast,Math.sin(a)*fast] }
      at[i]=at[i].map((v,k)=>Math.max(HOME[k]-REACH,Math.min(HOME[k]+REACH,v+go[i][k])))
    }
    // The dog runs off beside them, or somebody waves to one or both.
    if(run&&now>run.at+10) run=null
    if(!run&&dice()<.004) { const c=at[0].map(v=>v/24); run={at:now,wait:.4,speed:120,path:[c,[c[0]+(dice()<.5?-30:30),c[1]+4]]} }
    if(dice()<.004) called=[[],[],[0,1],[0],[1]][Math.floor(dice()*5)]
    const trip=v=>({...v.scene.trip,spots:[],point:null,eggs:{},ranch:{...v.scene.trip.ranch,t:now,called,acts:run?{strap:run}:{}}})
    const seats=[0,1].map(me=>{const v=D.view[me];return {me,s:{...v,scene:{...v.scene,trip:trip(v)},players:v.players.map((p,i)=>({...p,pos:at[i]}))}}})
    W.frame(now,seats)
    const next=side(now*1000,true,at[0],at[1],{apart:W.seenApart()})
    if(right!==null&&next!==right) { r.swaps++; r.hasty+=!W.seenApart()&&whole<1.9; if(W.seenApart()&&now-opened>.05&&now-opened<1.9) r.late++ }
    right=next
    whole=W.seenApart()?0:whole+1/60
    r.wrong+=right&&whole>2.1
    for(const {s,me} of seats) try{W.drawView(paper,s,me,w,h,now,{split:true,clip:me===1,defer:true,pts:at,right:+!right,tags:['1P','2P'],focus:[null,null]})}catch(e){if(e!==ready)throw e}
    const [a,b]=[0,1].map(i=>W.viewOf(i)), gap=Math.hypot(a.x-b.x,a.y-b.y), apart=W.partedHalves()
    if(W.seenApart()&&!was) opened=now
    was=W.seenApart()
    // Two halves that come together may need a moment; from then on it is one picture until they part.
    r.frames++; r.whole+=!apart
    if(apart) one=false; else if(gap<.01) one=true; else if(one) r.torn=Math.max(r.torn,gap)
    if(one) r.led+=Math.hypot(a.x+w/2-(at[0][0]+at[1][0])/2,a.y+h/2-(at[0][1]+at[1][1])/2)>60
  }
  res.push(r)
}
out(res)"""

# One of two who watch the dog walks away for good, while it still runs.
LEAVE = """
const ready=new Error('the cameras are known'), paper=new Proxy({},{get:(o,k)=>k==='save'?()=>{throw ready}:none,set:()=>true}), res=[]
for(const [w,h] of [[450,253],[360,270]]) for(const goes of [0,1]) {
  now+=30
  const at=[[950,640],[980,640]], T=now, run={at:T,wait:.3,speed:100,path:[[40,26.6],[70,26.6]]}, off=[]
  let torn=0
  for(let n=0;n<60*7;n++) {
    now+=1/60; if(n>60*2) at[goes]=[at[goes][0]-2.6,at[goes][1]]
    const seats=[0,1].map(me=>{const v=D.view[me];return {me,s:{...v,scene:{...v.scene,trip:{...v.scene.trip,spots:[],point:null,eggs:{},ranch:{...v.scene.trip.ranch,t:now,called:[],acts:{strap:run}}}},players:v.players.map((p,i)=>({...p,pos:at[i]}))}}})
    W.frame(now,seats)
    for(const {s,me} of seats) try{W.drawView(paper,s,me,w,h,now,{split:true,clip:me===1,defer:true,pts:at,tags:['1P','2P'],focus:[null,null]})}catch(e){if(e!==ready)throw e}
    const [a,b]=[0,1].map(i=>W.viewOf(i)), stays=[a,b][1-goes]
    if(!W.partedHalves()) torn=Math.max(torn,Math.hypot(a.x-b.x,a.y-b.y))
    off.push(Math.round(stays.x+w/2-at[1-goes][0]))
  }
  const far=Math.max(...off.slice(0,121)), back=off.findIndex((v,n)=>n>121&&v<20)
  res.push({w,goes,torn,far,back,again:Math.max(...off.slice(back))})
}
out(res)"""

# Frames by hand: away() while the two are in different places or one of them fights, frame() on one map.
FRAMES = """
const {createSides}=await import(url+'world/couch_sides.js'), [w,h]=[450,253]
const ready=new Error('the cameras are known'), paper=new Proxy({},{get:(o,k)=>k==='save'?()=>{throw ready}:none,set:()=>true})
let at, side=createSides(), right=null, called=[]
const show=(only,house,merged,fight)=>{ now+=1/60
  const seats=[0,1].map(me=>{const v=D.view[me];return {me,s:{...v,scene:{...v.scene,trip:{...v.scene.trip,spots:[],point:null,eggs:{},ranch:{...v.scene.trip.ranch,t:now,called,acts:{}}}},players:v.players.map((p,i)=>({...p,pos:at[i],region:house&&i!==only?p.region+1:p.region}))}}}).filter(q=>only===null||q.me===only)
  right=side(now*1000,merged,at[0],at[1],{apart:W.seenApart(),fight})
  W.frame(now,seats)
  for(const {s,me} of seats) try{W.drawView(paper,s,me,w,h,now,merged?{split:true,clip:me===1,defer:true,pts:at,right:+!right,tags:['1P','2P'],focus:[null,null]}:{split:false,center:null,tags:['1P','2P'],focus:[null,null]})}catch(e){if(e!==ready)throw e}
}
const frame=(n=1)=>{for(;n>0;n--)show(null,false,true,false)}, away=(house)=>show(0,house,false,!house)
"""
BACK = FRAMES+"""
const res=[]
for(const house of [true,false]) for(const far of [300,60]) {
  side=createSides(); at=[[940,640],[980,640]]; now+=30; frame(60)
  const before=right
  for(let n=0;n<180;n++){at=[[Math.min(980+far,at[0][0]+2),640],at[1]];away(house)}
  const got=[]; for(let n=0;n<60;n++){frame();got.push(right)}
  res.push([before,W.partedHalves(),got.every(v=>v===before)])
}
out(res)"""
CALLED = FRAMES+"""
at=[[700,640],[1000,640]]; now+=30; called=[1]
const off=()=>Math.round(W.viewOf(1).x+w/2-at[1][0]), res=[]
frame(120); res.push(off())
while(at[0][0]<960){at=[[at[0][0]+3,640],at[1]];frame()} frame(120); res.push(W.partedHalves())
while(at[0][0]>700){at=[[at[0][0]-3,640],at[1]];frame()} frame(120); res.push(off())
out(res)"""

# One stops below the other where the pictures have begun to part and no line is to be seen yet, goes on, and comes back.
STOPS = FRAMES+"""
at=[[957,560],[900,600]]; now+=30; frame(150)
const res=[[W.partedHalves(),W.seenApart(),right]], look=()=>res.push([W.partedHalves(),W.seenApart(),right])
const go=(step,until)=>{ for(let n=0;n<200&&!until();n++){at=[at[0],[900,at[1][1]+step]];frame()} }
go(2,()=>W.partedHalves()); frame(180); look()
go(2,W.seenApart); frame(3); look()
go(-2,()=>!W.seenApart()); look(); frame(180); look()
out(res)"""

# 2P stands near the western edge, further west than 1P but with the panels on the right.
EDGE = """
const ready=new Error('the cameras are known'), paper=new Proxy({},{get:(o,k)=>k==='save'?()=>{throw ready}:none,set:()=>true}), res=[]
for(const [w,h] of [[450,253],[360,270]]) for(const x of [40,120,204]) {
  now+=30
  const at=[[732,492],[x,588]]
  for(let n=0;n<180;n++) {
    now+=1/60
    const seats=[0,1].map(me=>{const v=D.view[me];return {me,s:{...v,scene:{...v.scene,trip:{...v.scene.trip,spots:[],point:null}},players:v.players.map((p,i)=>({...p,pos:at[i]}))}}})
    W.frame(now,seats)
    for(const {s,me} of seats) try{W.drawView(paper,s,me,w,h,now,{split:true,clip:me===1,defer:true,pts:at,right:1,tags:['1P','2P'],focus:[null,null]})}catch(e){if(e!==ready)throw e}
  }
  const [a,b]=[0,1].map(i=>at[i][0]-W.viewOf(i).x)
  res.push([a>12&&a<w/2-12, b>w/2+12&&b<w-12])
}
out(res)"""

# 2P stands by the ditch at the southern edge of the misty woods, on the other side of 1P than the panels.
SOUTH = """
const ready=new Error('the cameras are known'), paper=new Proxy({},{get:(o,k)=>k==='save'?()=>{throw ready}:none,set:()=>true}), res=[]
for(const [w,h] of [[450,253],[360,270],[640,360]]) for(const y of [1044,1092]) for(const right of [0,1]) {
  now+=30
  const at=[[768,600],[right?500:1050,y]]
  for(let n=0;n<180;n++) {
    now+=1/60
    const seats=[0,1].map(me=>{const v=D.view[me];return {me,s:{...v,scene:{...v.scene,trip:{...v.scene.trip,spots:[],point:null}},players:v.players.map((p,i)=>({...p,pos:at[i]}))}}})
    W.frame(now,seats)
    for(const {s,me} of seats) try{W.drawView(paper,s,me,w,h,now,{split:true,clip:me===1,defer:true,pts:at,right,tags:['1P','2P'],focus:[null,null]})}catch(e){if(e!==ready)throw e}
  }
  res.push(Math.max(...[0,1].map(i=>W.viewOf(i).y+h-48*24)))
}
out(res)"""


# The picture parts while both are in a talk or a scene, and they stand the other way round than their halves.
SCENE = """
const {createSides}=await import(url+'world/couch_sides.js'), side=createSides(), a=[900,640], b=[1000,640], right=[]
let t=0
const go=(n,step,o)=>{ let v; for(;n>0;n--) { a[0]+=step; v=side(t+=16,true,a,b,o) } right.push(v) }
go(30,0,{}); go(60,4,{open:true}) // led past the friend by the scene
go(60,0,{open:true,apart:true}); go(60,0,{apart:true}); go(1,1,{apart:true}); go(200,0,{apart:true})
out(right)"""

# The same in one picture, a step apart: set down by the scene; afterwards nobody walks far.
MOVED = """
const {createSides}=await import(url+'world/couch_sides.js'), res=[]
for(const [told,x] of [[true,870],[false,820],[true,895]]) {
  const side=createSides(), a=[900,640], b=[930,640], right=[]
  let t=0
  const go=(n,step,o)=>{ let v; for(;n>0;n--) { a[0]+=step; v=side(t+=16,true,a,b,o) } right.push(v) }
  go(30,0,{}); go(9,0,{told}); [a[0],b[0]]=[900,x]; go(9,0,{told}); go(60,0,{}); go(2,1,{}); go(300,0,{})
  res.push(right)
}
out(res)"""


class OnePicture(unittest.TestCase):
    def test_a_scene_that_moves_them_changes_no_side_in_one_picture(self):
        self.assertEqual([[False]*6]*3, draw(game('ranch', ((40, 26), (41, 26))), MOVED))

    def test_coming_back_from_a_house_or_a_battle_keeps_the_sides(self):
        got = draw(game('ranch', ((40, 26), (41, 26))), BACK)
        self.assertEqual([[False, True, True], [False, False, True]]*2, got)

    def test_halves_that_opened_during_a_scene_turn_with_the_first_step_after_it(self):
        """They stayed the wrong way round for two seconds of walking, and Gyarados between them was cut by both."""
        # Nothing changes places while they share it, nor while both still stand there afterwards.
        self.assertEqual([False, False, False, False, True, True], draw(game('ranch', ((40, 26), (41, 26))), SCENE))

    def test_pictures_that_begin_to_part_are_one_until_it_is_seen(self):
        """It looked like one picture, with the menu and the buttons of 1P on the right."""
        # The first player stands above and further right: parted, seen, 1P on the right.
        self.assertEqual([[False, False, False], [True, False, False], [True, True, True], [True, False, True], [True, False, False]],
                         draw(game('ranch', ((40, 26), (41, 26))), STOPS))

    def test_whoever_is_called_still_looks_there_after_the_friend_came_by(self):
        first, parted, again = draw(game('ranch', ((40, 26), (41, 26))), CALLED)
        self.assertFalse(parted)
        self.assertLess(first, -250)
        self.assertEqual(first, again)

    def test_walking_about_at_random_in_two_sizes_of_window(self):
        got = draw(game('ranch', ((40, 26), (41, 26))), WALK)
        for r in got:
            with self.subTest(size=r['w'], seed=r['seed']):
                self.assertEqual(0, r['torn'], r)
                self.assertEqual(0, r['wrong'], r)  # long in one picture, and 1P still on the right
                self.assertEqual(0, r['hasty'], r)  # back to the left as soon as the halves met
                self.assertEqual(0, r['late'], r)  # never while the halves open
        self.assertGreater(min(r['whole'] for r in got), 100, got)
        self.assertGreater(sum(r['led'] for r in got), 300, got)  # the story did turn the picture
        self.assertGreater(sum(r['swaps'] for r in got), 10, got)

    def test_the_half_that_stays_does_not_turn_to_the_dog_again(self):
        got = draw(game('ranch', ((40, 26), (41, 26))), LEAVE)
        for r in got:
            with self.subTest(size=r['w'], goes=r['goes']):
                self.assertEqual(0, r['torn'], r)
                self.assertGreater(r['far'], 100, r)
                self.assertGreater(r['back'], 0, r)
                self.assertLess(r['again'], 60, r)

    def test_a_half_at_the_edge_of_the_map_still_shows_its_trainer(self):
        got = draw(game('ranch', ((40, 26), (41, 26))), EDGE)
        self.assertEqual([[True, True]]*6, got)

    def test_a_half_at_the_southern_edge_ends_with_the_map(self):
        got = draw(game('fog_woods', ((32, 25), (43, 43))), SOUTH)
        self.assertEqual(12, len(got))
        self.assertLessEqual(max(got), 0, got)


if __name__ == '__main__':
    unittest.main()
