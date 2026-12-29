"""One screen for two trainers: nobody is cut by the line between the halves, stands under a dialogue box
or is covered by a window of the other one (web/world/split_view.js, web/world.js)."""
from pathlib import Path
import unittest

from picture import draw, game
from test_labels import node

WEB = Path(__file__).resolve().parents[1]/'web'

ARRANGE = """
  const S=await import(url+'world/split_view.js'), C=await import(url+'world/camera.js'), w=480, h=270, W=1500, H=1200
  const clamp=(v,a,b)=>Math.max(a,Math.min(b,v)), corner=(x,y,low=0)=>[clamp(x,0,W-w),clamp(y,0,H-h+low)]
  let t=0
  // Both stand still for `frames` frames; the last picture. bodies: where they are on the screen.
  const look=(p,q,more={},frames=90)=>{
    let out; const pts=more.pts||[p,q]
    for(let n=0;n<frames;n++){ t+=1/60
      const parts=C.halves(pts,w,h,(u,v)=>corner(u-w/2,v-h/2))
      out=S.arrange({t,w,h,parts,corner,people:[{at:p,...more.first},{at:q,...more.second}],...more}) }
    out.bodies=[p,q].map((at,i)=>S.bodyAt([at[0]-out.at[i][0],at[1]-out.at[i][1]],[more.first,more.second][i]||{}))
    return out }
  const along=([a,b,c,d],u)=>[[a,b],[c,b],[a,d],[c,d]].map(([x,y])=>(x-w/2)*u[0]+(y-h/2)*u[1])
  // The space between each trainer and the line, or null in one whole picture.
  const clear=o=>o.half&&[o.off-Math.max(...along(o.bodies[0],o.u)),Math.min(...along(o.bodies[1],o.u))-o.off]
  const inside=o=>o.bodies.every(([a,b,c,d])=>a>=-20&&c<=w+20&&d<=h+1)
"""


class Line(unittest.TestCase):
    def test_the_line_never_touches_a_trainer(self):
        got = node(ARRANGE+"""
          let worst=99, split=0, off=0
          const spots=[[20,40],[20,600],[20,1190],[700,40],[700,600],[700,1190],[1480,40],[1480,600],[1480,1190]]
          for(const p of spots) for(let n=0;n<24;n++) for(const d of [90,130,170,230,300,520]) {
            const q=[p[0]+d*Math.cos(n*Math.PI/12),p[1]+d*Math.sin(n*Math.PI/12)]
            if(q[0]<12||q[0]>W-12||q[1]<40||q[1]>H-10) continue
            for(const up of [0,14]) { t+=5; const o=look(p,q,{first:{up},second:{wide:up?16:0}},1), c=clear(o); if(!inside(o)) off++
              if(c && o.shown>.02) { split++; worst=Math.min(worst,...c) } } }
          out([split>300,worst>3,off])""")
        self.assertEqual([True, True, 0], got)

    def test_panels_in_the_corners_and_the_edge_of_the_map_do_not_push_one_over_it(self):
        got = node(ARRANGE+"""
          const panels=[[0,0,60,110],[420,0,480,110]], worst=[]
          for(let n=0;n<48;n++) { const q=[700+400*Math.cos(n*Math.PI/24),600+400*Math.sin(n*Math.PI/24)]
            const o=look([700,600],q,{controls:panels}); worst.push(Math.min(...clear(o)))
            for(const b of o.bodies) if(panels.some(r=>S.overlap(b,r))) worst.push(-1) }
          out(Math.min(...worst)>3)""")
        self.assertTrue(got)

    def test_one_step_moves_picture_and_line_only_a_little(self):
        got = node(ARRANGE+"""
          let old=null, jump=0, turn=0
          for(let d=60;d<420;d+=1.5) { const o=look([40,600],[40+d*.5,600+d*.86],{controls:[[0,0,60,110],[420,0,480,110]]},1)
            if(old) { o.at.forEach((p,i)=>{ jump=Math.max(jump,Math.hypot(p[0]-old.at[i][0],p[1]-old.at[i][1])) }); if(o.half&&old.half) turn=Math.max(turn,Math.abs(o.off-old.off)) }
            old=o }
          out([jump<6,turn<6])""")
        self.assertEqual([True, True], got)


class Boxes(unittest.TestCase):
    BOX = '[[45,132,435,264]]'

    def test_the_halves_stand_upright_while_a_box_lies_over_the_lower_one(self):
        got = node(ARRANGE+"""
          const box=%s, tall=look([700,300],[720,700],{boxes:box})
          const above=o=>o.bodies.every(b=>!box.some(r=>S.overlap(b,r))&&b[1]>=0)
          const after=look([700,300],[720,700],{boxes:[]},120)
          out([above(tall),Math.abs(tall.u[1])<.01,Math.min(...clear(tall))>20,after.u[1]>.9])""" % self.BOX)
        self.assertEqual([True, True, True, True], got)

    def test_whoever_speaks_is_in_the_picture_as_well(self):
        got = node(ARRANGE+"""
          const box=%s, o=look([700,300],[720,700],{boxes:box,speakers:[null,[750,730]]}), a=750-o.at[1][0], b=730-o.at[1][1]
          out([a>w/2+10&&a<w-10,b-44>0,b+8<=132])""" % self.BOX)
        self.assertEqual([True, True, True], got)

    def test_upright_halves_show_nothing_beyond_the_map(self):
        """They stand the other way round than their panels, at every edge, without and with a box."""
        got = node(ARRANGE+"""
          const res=[], most=[0,0,0,0]
          for(const [x,y] of [[40,60],[40,600],[40,1185],[700,60],[700,1185],[1460,60],[1460,600],[1460,1185]]) for(const boxes of [[],%s]) for(const seat of [0,1]) for(const up of [-150,0,150]) {
            const q=[x<W/2?x+500:x-500,clamp(y+up,60,1185)], pts=seat?[q,[x,y]]:[[x,y],q]; look([700,600],[720,600],{},120) // side by side again: the halves turn back
            // Whoever stands on the left has the panels on the right.
            const right=pts[0][0]<pts[1][0]?0:1, o=look(...pts,{boxes,right}), top=boxes.length?132:h
            res.push(Math.abs(o.u[1])<.01&&(o.u[0]>0)===!!right&&o.bodies.every(b=>b[1]>=0&&b[3]<=top))
            o.at.forEach(([u,v],i)=>{ const l=(i===0)===(o.u[0]>0)?0:w/2; [-(u+l),u+l+w/2-W,-v,v+top-H].forEach((n,k)=>most[k]=Math.max(most[k],n)) })
          }
          out([res.length,res.every(Boolean),most])""" % self.BOX)
        self.assertEqual([96, True], got[:2])
        self.assertLess(max(got[2]), 1, 'west, east, north, south')

    def test_the_box_of_one_leaves_the_half_of_the_other_free(self):
        """In a gym 1P stood above, and their box lay over the lower half of 2P, who was beside it."""
        got = node(ARRANGE+"""
          const mine=q=>[Object.assign(q,{seat:0})], res=[]
          for(const box of [mine([5,170,235,265]),[[5,170,235,265]]]) { t+=5; const o=look([600,500],[660,760],{boxes:box,right:1}); res.push(o.u[0]>.99) }
          out(res)""")
        self.assertEqual([True, False], got)

    def test_a_box_with_room_above_leaves_the_split_alone(self):
        got = node(ARRANGE+"""
          const o=look([400,600],[900,620],{boxes:[[45,170,435,264]]}); out([o.u[0]>.99,o.bodies.every(b=>b[3]<=171)])""")
        self.assertEqual([True, True], got)


class Steady(unittest.TestCase):
    """While the halves stand upright, nothing jumps: neither with the next line nor when all is closed."""
    STEP = ARRANGE+"""
      const TWO=[[700,300],[720,700]], tall=y=>[[45,y,435,264]], who=(x,y)=>({box:[x-24,y-46,x+24,y+8],face:0})
      let old=null
      // The largest step of a camera in one frame, and the one in the first frame.
      const steps=(more,frames=70)=>{ let most=0, first=null
        for(let n=0;n<frames;n++){ const o=look(...TWO,{right:1,...more},1)
          const d=old?Math.max(...o.at.map((a,i)=>Math.hypot(a[0]-old.at[i][0],a[1]-old.at[i][1]))):0
          first??=d; most=Math.max(most,d); old=o }
        return [first,most] }
    """

    def test_lines_speakers_and_gaps(self):
        got = node(self.STEP+"""
          const res={}
          for(const [kind,talk] of [['speaker',q=>({speakers:[null,q]})],['thing',q=>({things:[[],[who(...q)]]})]]) {
            const at=[770,700], go=(name,more,frames)=>res[kind+' '+name]=steps(more,frames)
            steps({},90); steps({boxes:tall(150),...talk(at)},120)
            go('higher box',{boxes:tall(130),...talk(at)}); go('lower box',{boxes:tall(150),...talk(at)})
            go('other side',{boxes:tall(150),...talk([665,700])}); go('nobody',{boxes:tall(150)}); go('back',{boxes:tall(150),...talk(at)})
            go('gap',{},6); go('next box',{boxes:tall(150),...talk(at)}); go('two boxes',{boxes:[...tall(150),[45,20,200,40]],...talk(at)})
            go('closed',{},100); go('at once again',{boxes:tall(150),...talk([665,700])},100) }
          out(res)""")
        for name, (first, most) in got.items():
            with self.subTest(name):
                self.assertLess(first, 2.5)
                # The turn of the halves itself is the fastest: half a second for the whole way.
                self.assertLess(most, 15 if 'closed' in name or 'again' in name else 8)

    def test_a_short_gap_and_a_shorter_line_move_nothing(self):
        got = node(self.STEP+"""
          const talk={speakers:[null,[770,700]]}
          steps({boxes:tall(130),...talk},150)
          out([steps({boxes:tall(150),...talk}),steps({},6),steps({boxes:tall(130),...talk})].flat().map(v=>+v.toFixed(2)))""")
        self.assertLess(max(got), .3)


class Windows(unittest.TestCase):
    def test_a_window_of_one_leaves_the_other_ones_picture_free(self):
        """right: whose panels, and so whose window, are on the right."""
        got = node(ARRANGE+"""
          const res=[]
          for(const seat of [0,1]) for(const right of [0,1]) for(const q of [[760,700],[600,600],[300,650],[705,300]]) for(const x of [0,760]) {
            const left=seat!==right, window=[{seat,rect:left?[4,60,236,200]:[244,60,476,200]}], p=x?[700,600]:[30,600], other=x?q:[q[0]-290,q[1]]
            const o=look(p,other,{windows:window,right}), friend=o.bodies[1-seat]
            res.push(!S.overlap(friend,window[0].rect) && friend[0]>=-5 && friend[2]<=w && Math.min(...clear(o)||[9])>3)
            look(p,other,{},60) }
          out(res)""")
        self.assertEqual([True]*32, got)

    def test_it_stays_while_they_change_places_behind_it(self):
        got = node(ARRANGE+"""
          const window=[{seat:0,rect:[4,60,236,200]}], res=[]
          look([600,600],[900,600],{windows:window,right:1})
          for(let n=0;n<=40;n++) { const o=look([600,600],[900-n*15,600+40*Math.sin(n/9)],{windows:window,right:1},12); res.push(!S.overlap(o.bodies[1],window[0].rect)) }
          out(res.filter(Boolean).length)""")
        # Only the moment of the turn itself, when they pass each other, may show less.
        self.assertGreaterEqual(got, 38)


    def test_a_small_room_moves_aside_as_a_whole(self):
        """It has no halves to turn, so the menu of one used to lie over the friend."""
        got = node(ARRANGE+"""
          const room=()=>[-90,-20], res=[]; let jump=0
          const go=(P,windows,frames=90)=>{ let o,old; for(let n=0;n<frames;n++){ t+=1/60; const parts=C.halves(P,w,h,room)
            o=S.arrange({t,w,h,parts,corner:room,people:P.map(at=>({at})),windows,right:1,can:false})
            if(old) jump=Math.max(jump,Math.abs(o.at[0][0]-old.at[0][0])); old=o }
            o.bodies=P.map((p,i)=>S.bodyAt([p[0]-o.at[i][0],p[1]-o.at[i][1]])); return o }
          for(const seat of [0,1]) for(const x of [30,90,150,210,270]) { const P=[[150,150],[150,150]]; P[1-seat]=[x,120]
            const window={seat,rect:seat?[244,10,476,260]:[4,10,236,260]}, before=go(P,[]), o=go(P,[window]), after=go(P,[])
            res.push(o.half===null&&!S.overlap(o.bodies[1-seat],window.rect)&&o.bodies[1-seat][0]>=0&&o.bodies[1-seat][2]<=w&&before.at[0][0]===-90&&after.at[0][0]===-90) }
          const both=go([[150,150],[90,150]],[{seat:0,rect:[4,10,236,260]},{seat:1,rect:[244,10,476,260]}]), wide=go([[150,150],[90,150]],[{seat:0,rect:[4,10,470,260]}])
          out([res,both.at[0][0],wide.at[0][0],jump])""")
        self.assertEqual([True]*10, got[0])
        self.assertEqual([-90, -90], got[1:3])
        self.assertLess(got[3], 15)

    def test_the_line_does_not_swing_round_when_they_pass_level(self):
        """The turn has one direction from its start. right: 1, so the first trainer goes from the right to the left."""
        got = node(ARRANGE+"""
          const res=[]
          for(const start of [0,.1,.2,.3,.4,.5]) for(const more of [{},{right:null}]) { let old=null, most=0; t+=5
            for(let n=0;n<240;n++){ const s=n/60, open=s>.4&&s<2.5
              const o=look([800,600],[600,600+(s-start-.6)*100],{right:1,...more,windows:open?[{seat:0,rect:[4,60,236,200]}]:[]},1)
              if(old&&o.shown>.2) most=Math.max(most,Math.acos(clamp(o.u[0]*old.u[0]+o.u[1]*old.u[1],-1,1))*180/Math.PI)
              old=o }
            res.push(most) }
          out(res)""")
        self.assertLess(max(got), 10)  # degrees in one frame


class Company(unittest.TestCase):
    """Whoever or whatever a trainer talks to or handles stays whole in the same half."""
    MORE = ARRANGE+"""
      // As drawn, from the feet: a sleeping Snorlax, Lapras, somebody on a bench, a haystack.
      const SHAPES={snorlax:[-36,-66,36,2],lapras:[-27,-48,27,2],bench:[-26,-36,26,6],person:[-12,-32,12,3]}
      const BOX=[[14,176,466,264]], M=await import(url+'world/subjects.js')
      const seen=(o,i,box)=>{ const b=box.map((v,n)=>v-o.at[i][n%2]), s=i?1:-1
        const beyond=o.half?Math.min(...along(b,o.u).map(v=>(v-o.off)*s)):9
        // how much of it is cut off by the line, the screen and the dialogue box
        return Math.max(-beyond,-b[0],-b[1],b[2]-w,b[3]-h) }
    """

    def test_all_of_it_wherever_the_friend_goes(self):
        got = node(self.MORE+"""
          const res={}
          for(const [name,q] of Object.entries(SHAPES)) for(const boxes of [[],BOX]) for(const seat of [0,1]) for(const [dx,dy] of [[0,-20],[26,0],[-26,0],[0,26]]) for(let n=0;n<16;n++) {
            const at=[700,600], foot=[at[0]+dx*(name==='person'?1:1.6),at[1]+dy], box=q.map((v,k)=>v+foot[k%2])
            const far=[at[0]+420*Math.cos(n*Math.PI/8),at[1]+420*Math.sin(n*Math.PI/8)], pts=seat?[far,at]:[at,far], things=[[],[]]
            things[seat]=[{box}]; t+=5
            const o=look(pts[0],pts[1],{things,boxes}), cut=seen(o,seat,box), clean=Math.min(...clear(o))
            const under=boxes.length?Math.max(...o.bodies.map(b=>b[3]-176),box[3]-o.at[seat][1]-176):0
            const r=res[name]||=[0,99,0]; r[0]=Math.max(r[0],cut); r[1]=Math.min(r[1],clean); r[2]=Math.max(r[2],under) }
          out(res)""")
        for name, (cut, clean, under) in got.items():
            with self.subTest(name):
                self.assertLess(cut, 1)
                self.assertGreater(clean, 3)
                self.assertLess(under, 4)

    def test_below_a_tall_one_with_the_box_at_the_bottom(self):
        """1P under Ampharos in Tide Town: the box used to lie over half of the trainer."""
        got = node(self.MORE+"""
          const box=[[45,174,435,264]], bad=[]
          for(const seat of [0,1]) for(const right of [0,1]) for(const at of [[700,600],[700,1190],[60,1190],[1440,700]]) for(const dx of [-30,30]) for(const [tall,dy] of [[64,24],[64,44],[90,30]]) for(let n=0;n<16;n+=2) for(const far of [170,420]) {
            const friend=[at[0]+far*Math.cos(n*Math.PI/8),at[1]+far*Math.sin(n*Math.PI/8)]
            if(friend[0]<20||friend[0]>W-20||friend[1]<60||friend[1]>H-8) continue
            const thing={box:[at[0]+dx-22,at[1]-dy-tall,at[0]+dx+22,at[1]-dy+2],face:0}, things=[[],[]]; things[seat]=[thing]
            const P=seat?[friend,at]:[at,friend]; t+=5
            const o=look(...P,{things,boxes:box,right}), own=o.bodies[seat]
            const covered=o.bodies.some(b=>S.overlap(b,box[0])||b[1]<-1||b[0]<-1||b[2]>w+1)
            // Trainer and creature together are higher than the free part in the last case: then its head and face.
            const part=tall===90?M.mainPart(thing,at):thing.box
            if(covered||Math.min(...clear(o)||[9])<3||seen(o,seat,part)>=1) bad.push([seat,right,at,dx,tall,n,far,own.map(Math.round),seen(o,seat,part)|0]) }
          out([bad.length,bad.slice(0,6)])""")
        self.assertEqual(0, got[0], got[1])

    def test_a_thing_between_two_who_have_just_parted(self):
        got = node(self.MORE+"""
          const bad=[]; let step=0
          for(const [dx,dy] of [[0,1],[.25,.97],[-.25,.97]]) { let old=null; t+=5
            for(let far=120;far<=230;far+=.5) { const q=[700+dx*far,600+dy*far], box=[707,616,763,688], things=[[{box}],[]]
              const o=look([700,600],q,{things},old?1:60), room=q[1]-44-688
              if(old) step=Math.max(step,...o.at.map((a,i)=>Math.hypot(a[0]-old.at[i][0],a[1]-old.at[i][1])))
              // From where the two pictures are apart by more than a hair, and the thing is above the other one.
              if(o.shown>.1&&room>8&&seen(o,0,box)>=1) bad.push([dx,far,seen(o,0,box)|0,room|0])
              old=o } }
          out([bad.slice(0,9),bad.length,step])""")
        self.assertEqual([], got[0], got[1])
        self.assertLess(got[2], 4)

    def test_at_the_edges_of_a_map(self):
        got = node(self.MORE+"""
          let worst=0, clean=99, bad=[]
          for(const p of [[20,60],[20,600],[20,1190],[700,60],[700,1190],[1480,60],[1480,600],[1480,1190]]) for(const seat of [0,1]) for(const name of ['person','bench','lapras']) for(const boxes of [[],BOX]) for(let n=0;n<16;n++) {
            const q=[p[0]+380*Math.cos(n*Math.PI/8),p[1]+380*Math.sin(n*Math.PI/8)]
            if(q[0]<20||q[0]>W-20||q[1]<60||q[1]>H-10) continue
            const foot=[clamp(p[0]+(p[0]>W/2?-34:34),30,W-30),p[1]], box=SHAPES[name].map((v,k)=>v+foot[k%2]), things=[[],[]]; things[seat]=[{box}]; t+=5
            const o=look(...(seat?[q,p]:[p,q]),{things,boxes}), cut=seen(o,seat,box); worst=Math.max(worst,cut); clean=Math.min(clean,...clear(o)); if(cut>=1) bad.push([name,seat,n,p,boxes.length,cut|0]) }
          out([worst,clean,bad.slice(0,8)])""")
        self.assertLess(got[0], 1, got[2])
        self.assertGreater(got[1], 3)

    def test_a_very_large_one_shows_its_head(self):
        got = node(self.MORE+"""
          const res=[]
          for(const face of [2,6]) for(const seat of [0,1]) for(let n=0;n<16;n++) for(const boxes of [[],BOX]) {
            const p=[700,600], q=[p[0]+420*Math.cos(n*Math.PI/8),p[1]+420*Math.sin(n*Math.PI/8)], thing={box:[600,440,810,590],face}, things=[[],[]]; things[seat]=[thing]; t+=5
            const o=look(...(seat?[q,p]:[p,q]),{things,boxes}); res.push([seen(o,seat,M.mainPart(thing,p)),Math.min(...clear(o))]) }
          out([Math.max(...res.map(r=>r[0])),Math.min(...res.map(r=>r[1]))])""")
        self.assertLess(got[0], 1)
        self.assertGreater(got[1], 3)

    def test_the_picture_glides_when_a_talk_begins_and_ends(self):
        got = node(self.MORE+"""
          const p=[700,300], q=[720,620], things=[[],[{box:SHAPES.snorlax.map((v,k)=>v+[720,596][k%2])}]]
          let jump=0, old=look(p,q)
          for(const on of [true,false]) for(let n=0;n<90;n++) { const o=look(p,q,on?{things}:{},1)
            jump=Math.max(jump,Math.abs(o.off-old.off),...o.at.map((a,i)=>Math.hypot(a[0]-old.at[i][0],a[1]-old.at[i][1]))); old=o }
          const base=look(p,q,{},200)
          out([jump,Math.abs(old.off-base.off)<.1])""")
        self.assertLess(got[0], 8)
        self.assertTrue(got[1])

    def test_whose_it_is(self):
        got = node(self.MORE+"""
          const box=[100,100,140,150], one={box}, n=a=>M.shareOut(a,[[120,160],[260,160]]).map(l=>l.length)
          out([n([[one],[{box:[...box]}]]),n([[],[one]]),n([[],[{box:[900,100,940,150]}]])])""")
        self.assertEqual([[1, 0], [0, 1], [0, 0]], got)


    def test_what_counts_as_handled(self):
        """Only what hands are on; walking past a bench or a tree leaves the picture alone."""
        got = node(self.MORE+"""
          const focus={pick:{id:{play:'b'},at:[5,5]}}, scene={rest:[null,null],play:[{id:'b'}],shakes:[],lines:[null,null]}
          const n=(o,f=focus)=>M.handled({...scene,...o},0,{focus:f,at:[132,150],look:{},rows:['','','','','T'.repeat(9)]}).length
          out([n({}),n({play:[{id:'b',ago:1}]}),n({play:[{id:'b',ago:9}]}),n({rest:[[0,0,'sit',0,0,'b'],null]}),
            n({shakes:[[5,4]]}),n({shakes:[[30,4]]}),n({lines:[{x:6,y:5},null]}),n({lines:[null,{x:6,y:5}]}),
            n({skillEvents:[[1,'x','cut','f',6,5,6,5],null]}),n({},null)])""")
        self.assertEqual([0, 1, 0, 1, 1, 0, 1, 0, 1, 0], got)
        # What hangs up high is where it is drawn, not over the grass below.
        got = node(self.MORE+"""
          const spots=[{id:'kite',x:5,y:5,high:[-18,-50]},{id:'sheep',x:5,y:5}]
          const box=site=>M.handled({trip:{spots},rest:[]},0,{focus:{pick:{id:{site},at:[5,5]}},at:[132,150],look:{},rows:[]}).map(q=>q.box)
          out([box('kite'),box('sheep')])""")
        self.assertEqual([[[98, 66, 130, 112]], []], got)
        # So are the signs over the night book, as long as somebody holds it open: they were cut off at the upper edge.
        got = node(self.MORE+"""
          const n=code=>M.handled({trip:{sprout:{code}},rest:[]},0,{at:[372,180],look:{},rows:[]}).map(q=>q.box[1]<100&&q.box[3]>130)
          out([n([]),n([0,1,2,3])])""")
        self.assertEqual([[], [True]], got)


class InTheWorld(unittest.TestCase):
    def test_whoever_sits_is_shown_whole(self):
        """The picnic mat is two steps from where its guest stood: the camera goes by the seat."""
        got = draw(game('windmill_meadow', ((39, 14), (39, 14))), """
          const at=[[948,348],[960,60]], rest=[[972,285,'sit',0,-10],null], res=[]
          art.wearColors=()=>({pants:'#333'})
          const go=(frames)=>{
            const states=[0,1].map(me=>({me,s:{...D.view[me],players:D.view[me].players.map((p,i)=>({...p,pos:at[i]})),scene:{...D.view[me].scene,rest}}}))
            for(let n=0;n<frames;n++){ now+=1/60; W.frame(now,states); states.forEach(({s,me})=>W.drawView(canvas(),s,me,480,270,now,{split:true,clip:me===1,defer:true,tags:['1P','2P'],focus:[null,null]})) } }
          go(60)
          const [mine,friend]=W.standingIn(0).map(b=>b.map(v=>v*480))
          out([mine[1]-friend[3]>14,mine[3]<270,mine.every((v,i)=>Math.abs(v-W.standingIn(1)[0][i]*480)<.01)])""")
        self.assertEqual([True, True, True], got)


class Panels(unittest.TestCase):
    """Buttons turn to glass while a trainer stands behind them (web/field/see_through.js)."""
    RUN = """
      const {createSeeThrough,inPixels}=await import(url+'field/see_through.js')
      const classes=new Set(), panel={closest:()=>null,classList:{toggle:(k,on)=>on?classes.add(k):classes.delete(k)},
        getBoundingClientRect:()=>({left:0,top:0,right:80,bottom:200,width:80,height:200})}
      const pass=createSeeThrough([['#nav','#nav button']],()=>[panel])
      const at=(x,now)=>{ pass(x===null?[]:[[x,40,x+30,90]],now); return classes.has('seeThrough') }
    """

    def test_glass_while_somebody_is_behind(self):
        got = node(self.RUN+"""
          const seen=[at(300,0),at(60,20)]
          for(let t=40;t<=2000;t+=20) at(60,t)
          seen.push(at(60,2020),at(200,2040),at(200,2800),at(null,2820))
          out(seen)""")
        self.assertEqual([False, True, True, True, False, False], got)

    def test_the_line_above_the_keys_fades_by_itself(self):
        """Somebody beside or behind the name of the creature does not turn the keys to glass."""
        frame = (WEB/'game/frame.js').read_text(encoding='utf-8')
        self.assertIn("['#actionDock', '#actionDock button'], ['#wildFocus', '#wildFocus:not(:empty)']", frame)
        css = (WEB/'css/field_hud.css').read_text(encoding='utf-8')
        self.assertIn('html.big-text #actionDock:has([data-slot=extra]) > #wildFocus { display:none }', css)

    def test_no_flicker_at_its_edge(self):
        got = node(self.RUN+"""
          let last=at(70,0), swaps=0
          for(let n=1;n<400;n++) { const now=at(n%2?76:84,n*20); swaps+=now!==last; last=now }
          out([swaps,last,inPixels([[.1,.2,.3,.4],null],1000)])""")
        self.assertEqual([0, True, [[100, 200, 300, 400]]], got)


class Wiring(unittest.TestCase):
    """What the two pages tell the shared picture."""

    def test_results_and_evolutions_are_windows_of_one_player(self):
        api, couch = ((WEB/name).read_text(encoding='utf-8') for name in ('game/couch_api.js', 'couch.js'))
        for name in ('#evoCeremony.open', 'dialog[open]', '.battle-result'):
            self.assertIn(name, api[api.index('const openWindow'):api.index('window.couchApi = ')])
        self.assertIn('windows: windowsOf, right: ss[right]?.me', couch)
        # The camera button is not drawn over them.
        self.assertIn('couchApi?.windows().length', (WEB/'photo/couch_camera.js').read_text(encoding='utf-8'))


class OneTalk(unittest.TestCase):
    BOX = "const box=[45,180,435,266], talk={boxes:[box],oneTalk:true}, whole=o=>[!o.half,o.bodies.every(b=>b[0]>=0&&b[1]>=0&&b[2]<=w&&!S.overlap(b,box)&&b[3]<=h)]\n"

    def test_both_reading_the_same_near_each_other_see_one_picture(self):
        got = node(ARRANGE+self.BOX+"""
          const p=[700,600], near=[[770,690],[1000,600],[620,520],[700,700],[960,560]], res=[]
          for(const q of near) for(const right of [1,0]) { t+=5; res.push(...whole(look(p,q,{...talk,right,speakers:[[715,590],[715,590]]}))) }
          const far=look(p,[1500-40,600],talk), alone=(t+=5,look(p,near[1],{...talk,oneTalk:false}))
          out([res.every(Boolean),!!far.half,!!alone.half])""")
        self.assertEqual([True, True, True], got)

    def test_only_the_trainers_and_the_speaker_have_to_fit(self):
        """Something else the talk is about may lie so low that it does not fit above the box."""
        got = node(ARRANGE+self.BOX+"""
          const p=[804,684], lamb=[{box:[792,752,828,784]}], res=[]
          for(const q of [[828,636],[780,636],[828,660],[780,684]]) for(const s of [[804,708],[780,756],p]) {
            t+=5; res.push(...whole(look(p,q,{...talk,right:1,things:[lamb,lamb],speakers:[s,s]}))) }
          // He speaks while he runs away: still one picture, never further from him.
          t+=5; const near=look(p,[780,684],{...talk,right:1,speakers:[p,p]}).at[0]; t+=5
          const away=look(p,[780,684],{...talk,right:1,speakers:[[770,960],[770,960]]})
          out([...res,...whole(away),away.at[0][1]>=near[1]])""")
        self.assertTrue(all(got), got)

    def test_it_comes_and_goes_without_a_jump(self):
        got = node(ARRANGE+self.BOX+"""
          t+=5; let old=look([700,600],[1000,640],{right:1}), jump=0, seen=[]
          for(let n=0;n<240;n++) { const o=look([700,600],[1000,640],n>30&&n<150?{...talk,right:1}:{right:1},1); seen.push(!o.half)
            jump=Math.max(jump,...o.at.map((p,i)=>Math.hypot(p[0]-old.at[i][0],p[1]-old.at[i][1]))); old=o }
          out([jump<12,seen[20],seen[140],seen[239],jump])""")
        self.assertEqual([True, False, True, False], got[:4], got)

    def test_a_line_shown_by_both_halves_is_written_once(self):
        got = node("""
          const left=[[0,0],[240,0],[240,270],[0,270]], right=left.map(([a,b])=>[a+240,b])
          const views=(gap)=>[{view:{x:100,y:0,w:480,h:270},half:left},{view:{x:100+gap,y:0,w:480,h:270},half:right}]
          let t=0; const who=(gap,x)=>{ t+=.02; const v=views(gap); return [0,1].map(i=>{L.begin(i,i,v[i].view,t,[],v[i].half,v[1-i]); return L.mine('a',x,130)}) }
          const both=[]; for(let x=120;x<330;x+=5) both.push(who(-240,x))   // both halves look at the same place
          const one=who(300,150), other=who(300,700)
          L.begin(0,'both',views(0)[0].view,t,[]); const whole=L.mine('a',150,130)
          const flips=[]; for(let n=0;n<60;n++) flips.push(who(-240,220+(n%2))[0])
          out([both.every(([a,b])=>a!==b),one,other,whole,new Set(flips).size])""")
        self.assertEqual([True, [True, False], [False, True], True, 1], got)


if __name__ == '__main__':
    unittest.main()
