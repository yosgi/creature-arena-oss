"""How the browser draws and plays the story of Windmill Meadow (web/maps/windmill_meadow_story.js)."""
import json
import subprocess
import unittest
from pathlib import Path

from stories.meadow_data import MEADOW
from world.regions import MAPS, center

CAMERA = (Path(__file__).resolve().parents[1] / 'web/world/camera.js').as_uri()
STORY = Path(__file__).resolve().parents[1] / 'web/maps/windmill_meadow_story.js'
# A canvas that counts pictures and new canvases. `drawn` lists the heroes and pictures of a frame.
PAGE = '''
  let canvases=0; const drawn=[], none=()=>{}
  const ctx=()=>new Proxy({},{get:(o,k)=>k in o?o[k]:k==='measureText'?s=>({width:s.length*5}):k==='drawImage'?i=>drawn.push(i):()=>{},set:(o,k,v)=>(o[k]=v,true)})
  globalThis.document={documentElement:{lang:'zh',hasAttribute:()=>false,classList:{contains:()=>false}},createElement:()=>(canvases++,{getContext:ctx})}
  globalThis.ImageData=class{};globalThis.matchMedia=()=>({matches:false});globalThis.localStorage={getItem:()=>null};globalThis.location={search:''}
  const ovals=[],heroes=[],art={rect:none,line:none,glow:none,oval:(...a)=>ovals.push(a),sprite:none,hero:(...a)=>heroes.push(a),dressed:(...a)=>a,imgs:{}}
  const S=await import(%s), c=ctx(), view={x:1000,y:350,w:640,h:360}
  const mead=(now,more={})=>({now,worn:[null,null],hair:'',gust:-99,fx:[],says:[],shove:[null,null],song:null,doze:[null,null,null],hop:[null,null],
    crumbs:false,dark:false,wet:false,gone:false,trail:false,slide:[null,null],...more})
  const frame=(trip,t,pos=[[1250,590],[1280,620]])=>{const o=[];S.draw(art,c,o,trip,view,pos,t);o.sort((a,b)=>a[0]-b[0]).forEach(q=>q[1]())}
''' % json.dumps(STORY.as_uri())


def node(script):
    out = subprocess.run(['node', '--input-type=module', '-e', PAGE+script], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


class View(unittest.TestCase):
    def test_its_camera_leaves_the_stories_of_other_maps_alone(self):
        """Another story shows both halves a place far from this trainer, and lets go of them at once."""
        got = node("""
          const own=[540,708,1], res=[]
          for(let n=0;n<120;n++) res.push(S.camera({bay:{}},0,1126,718,450,253,50+n/60,[],own))
          const back=S.camera({bay:{}},0,652,714,450,253,52,[],own)
          console.log(JSON.stringify([res.every(([x,y,on])=>x===1126 && y===718 && !on),back]))""")
        self.assertEqual([True, [652, 714, False]], got)

    def test_both_have_their_hands_on_what_they_do_with_snorlax(self):
        """Pushing touches its cheek, the bread and the flute are held; the friend, and everybody
        before and after, keeps their hands to themselves."""
        got = node('''
          const at=[[1260,556],[1260,588]], out={}
          const go=(name,t0,more,i,secs)=>{ const s={players:[{region:5},{region:5}],scene:{trip:{mead:mead(t0,more)}}}; let h
            for(let k=0;k<=secs*20;k++) h=S.holds(art,c,s,i,at,6,null,t0+k/20)
            h?.under?.(art); h?.over?.(art)
            out[name]=h&&[Math.round(h.x-at[i][0]),h.hands,h.face] }
          go('nothing',10,{},0,1)
          go('push',20,{shove:[20,20]},0,1); go('push2',20,{shove:[20,20]},1,1)
          const move=(way,phase,n,at)=>({move:{way,phase,at,n,lead:0,both:true}})
          go('bread',40,move('bread','hands',2,40),0,.8); go('fan',40,move('bread','hands',2,40),1,.8)
          go('flute',60,move('flute','hands',2,60),0,.8); go('clap',60,move('flute','hands',2,60),1,.8); go('rest',60,move('flute','hands',2,60),1,3)
          go('eaten',80,move('bread','show',4,80),0,3); go('gone',100,{gone:true,...move('bread','hands',2,100)},0,1)
          console.log(JSON.stringify(out))''')
        self.assertEqual([None]*6, [got[k] for k in ('nothing', 'fan', 'clap', 'rest', 'eaten', 'gone')])
        self.assertEqual([29, 36], [got[k][0] for k in ('push', 'push2')])
        self.assertGreaterEqual(got['bread'][0], 8)
        for k in ('push', 'push2', 'bread', 'flute'):
            self.assertEqual(6, got[k][2], k)
            for x, y in got[k][1]:
                self.assertTrue(6 <= x <= 13 and -24 <= y <= -2, (k, x, y))

    def test_nobody_stands_in_a_friend_who_has_their_hands_on_something(self):
        """Wherever the friend stands, once both have settled one sees two people beside each other."""
        from world.maps import windmill_meadow as W
        from world.regions import MAPS, Z
        spots = [[s['id'], s['at'][0]*24+12+dx, s['at'][1]*24+12+dy, -1 if face < 4 else 1]
                 for s in W.PLAY if 'work' in s for dx, dy, face in s['work']]
        spots += [[s['id'], s['at'][0]*24+12+q[0], s['at'][1]*24+21+q[1], 0] for s in W.PLAY for q in s.get('seats', ())]
        got = node('''
          const rows=%s, spots=%s, bad=[]; let t=0, moved=0, tried=0
          const open=(x,y)=>[-6,6].every(d=>'.=+,'.includes(rows[Math.floor(y/24)]?.[Math.floor((x+d)/24)]??'T'))
          const settle=(s,at,busy)=>{ t+=5; let q; for(let k=0;k<20;k++) q=S.room(s,at,[true,true],busy,rows,t+k/20); return q }
          const alone=(p,q)=>Math.abs(p[0]-q[0])>=19.9||q[1]-p[1]>=35.9||p[1]-q[1]>=19.9
          const players=[{region:5},{region:5}]
          for(const seat of [0,1]) for(const [id,x,y,way] of spots) for(let u=-40;u<=40;u+=5) for(let v=-40;v<=48;v+=6) {
            if(!open(x+u,y+v)) continue
            const at=[]; at[seat]=[x,y]; at[1-seat]=[x+u,y+v]; tried++
            const q=settle({players,scene:{trip:{}}},at,i=>i===seat?[x,y,way]:null)
            if(q[1-seat].join()!==at[1-seat].join()) moved++
            if(!alone([x,y],q[1-seat])||!open(...q[1-seat])||Math.hypot(u+x-q[1-seat][0],v+y-q[1-seat][1])>52) bad.push([id,seat,u,v,q[1-seat][0]-x,q[1-seat][1]-y])
          }
          // The bread and the flute at the big sleeper, from every place in front of it.
          for(const way of ['bread','flute']) for(const n of [0,3]) for(let x=1190;x<=1280;x+=10) for(let y=556;y<=620;y+=8) for(let u=-30;u<=30;u+=5) for(let v=-30;v<=42;v+=6) {
            if(!open(x+u,y+v)||x+u>1280) continue
            t+=5; tried++; const at=[[x,y],[x+u,y+v]], s={players,scene:{trip:{mead:null}}}; let q,h
            for(let k=0;k<20;k++) { const now=t+k/20; s.scene.trip.mead=mead(now,{crumbs:true,move:{way,phase:'hands',at:t,n,lead:0,both:true}}); q=S.room(s,at,[true,true],()=>null,rows,now); h=S.holds(art,c,s,0,q,6,null,now) }
            if(!alone([h.x,y],q[1])||q[1][0]>1281&&q[1][1]<624) bad.push([way,n,x,y,u,v,q[1][0]-h.x,q[1][1]-y])
          }
          // A friend who walks past is left alone.
          const at=[[100,100],[104,102]], past=settle({players:[{region:5},{region:5,moving:true}],scene:{trip:{}}},at,i=>i?null:[100,100,1])
          console.log(JSON.stringify([bad.length,bad.slice(0,12),tried,moved,past]))''' % (json.dumps(MAPS[Z('windmill_meadow')]['rows']), json.dumps(spots)))
        self.assertEqual([0, []], got[:2])
        self.assertGreater(got[2], 5000)
        self.assertGreater(got[3], 300)
        self.assertEqual([[100, 100], [104, 102]], got[4])

    def test_the_camera_keeps_the_face_of_snorlax_in_the_picture(self):
        """While it sits up, stands and walks away, on a large and on a small screen, with the two in view."""
        got = node('''
          const out=[], feet=[[1212,612],[1260,612]]; let t=100
          for(const [w,h] of [[640,360],[422,195]]) for(const way of ['bread','flute','lullaby','fight']) {
            const at=t+1; let worst=[999,999]
            for(let k=0;k<300;k++) { t+=1/30; const now=t, walking=k>250
              const m=mead(now,walking?{walk:{at,speed:0,path:[[1372,588],[1300,588]]}}:{move:{way,phase:'show',at,n:4,lead:0,both:true}})
              const [,cy]=S.camera({mead:m},0,1240,600,w,h,t,feet); if(k<90) continue
              worst=[Math.min(worst[0],595-124-(cy-h/2)),Math.min(worst[1],cy+h/2-612)] }
            for(let k=0;k<200;k++) { t+=1/30; var back=S.camera({mead:mead(t)},0,1240,600,w,h,t,feet) }
            out.push([...worst.map(Math.round),back[1],back[2]]) }
          console.log(JSON.stringify(out))''')
        for face, feet, y, leads in got:
            self.assertGreaterEqual(face, 0)
            self.assertGreaterEqual(feet, 20)
            self.assertEqual([600, False], [y, leads])

    def test_after_the_battle_its_face_stays_clear_of_the_buttons(self):
        got = node('''
          const out=[]; let t=100
          for(const [w,h] of [[640,360],[422,195]]) { const at=t; let x=-999, left=999
            for(let k=0;k<240;k++) { t+=1/30; const u=1372-k*.7, m=mead(t,{move:{way:'fight',phase:'leave',at,n:0,lead:0,both:true},walk:{at,speed:0,path:[[u,595],[u-9,600]]}})
              const feet=[[1140,636],[1140,660]], [cx]=S.camera({mead:m},0,1140,640,w,h,t,feet); if(k<60||Math.abs(u-1140)>w/2+40) continue
              x=Math.max(x,u+34-(cx+w/2)); left=Math.min(left,1140-(cx-w/2)) }
            out.push([Math.round(x),Math.round(left)]) }
          console.log(JSON.stringify(out))''')
        self.assertLessEqual(got[0][0], -72, got)  # as wide as the buttons at the side
        self.assertGreaterEqual(got[0][1], 100)  # and the two are not under those on the left
        self.assertGreaterEqual(got[1][1], 60)

    def test_near_each_other_they_wake_it_in_one_picture(self):
        """Wherever the two stand in front of the lane: one Snorlax, its face and both of them in the picture."""
        from picture import draw, game  # they start a whole server
        from stories.meadow_data import ASIDE, BACK, FRONT
        g = game('windmill_meadow', ((50, 24), (52, 24)))
        g.field.flags['meadow_met'] = '1'
        g.field.tide_story['active'] = True
        led = [pair for places in (FRONT, BACK, ASIDE['fight']) for pair in (places, places[::-1])]
        free = [((52, 24), (55, 26)), ((55, 26), (50, 24)), ((51, 29), (55, 26)), ((50, 20), (51, 27)), ((47, 24), (52, 22))]
        points = [[center(*c) for c in pair] for pair in led+free]
        got = draw(g, 'const PAIRS=%s, LED=%d;' % (json.dumps(points), len(led))+"""
          const M=await import(url+'maps/windmill_meadow_story.js'), base=D.view[0].scene.trip.mead, bad=[]
          const move=(way,phase,at,walk)=>({move:{way,phase,at,n:4,lead:0,both:true},...walk&&{walk:{at:0,speed:0,path:[[1300,596],walk]}}})
          const stages=[move('flute','hands',-1),move('bread','hands',-1),...['flute','bread','fight','lullaby'].map(q=>move(q,'show',-3)),
            move('flute','show',-7.5),move('flute','leave',-1,[1290,560]),move('fight','leave',-1,[1270,640])]
          for(const size of [[450,270],[640,360]]) for(const stage of stages) for(const at of PAIRS) {
            if(stage.move.phase!=='hands' && PAIRS.indexOf(at)>=LED) continue
            now+=30
            for(let n=0;n<90;n++) {
              for(const v of D.view) v.scene.trip.mead={...base,now,crowd:[0,1],move:{...stage.move,at:now+stage.move.at},...stage.walk&&{walk:{...stage.walk,at:now}}}
              couch(at,{size},1) }
            const [a,b]=[0,1].map(i=>({...W.viewOf(i)})), [u,v]=M.faceNow(D.view[0].scene.trip.mead,now)
            const holds=([x0,y0,x1,y1])=>x0>=a.x&&y0>=a.y&&x1<=a.x+a.w&&y1<=a.y+a.h
            if(a.x!==b.x||a.y!==b.y||!holds([u-24,v-26,u+24,v+18])||!at.every(([x,y])=>holds([x-14,y-44,x+14,y+8]))) bad.push([size[0],stage.move,at,a,b]) }
          out(bad)""")
        self.assertEqual([], got)

    def test_played_on_small_screens_it_stays_one_picture(self):
        """After a battle the friend stands to the right or eight cells below: one picture to the end, from further
        away. And whoever jumps on the belly stays in it."""
        from picture import draw, game  # they start a whole server
        from test_meadow_story import game as meadow, wake

        def play(friend, jump=False):
            f, frames = meadow(), []
            f.flags['meadow_met'] = '1'
            f.players[0]['pos'], f.players[1]['pos'] = center(30, 22) if jump else center(52, 23), center(*friend)
            if jump:
                f.flags.update(road='1', road_method='bread', mead_flour='0')
                f.act(0, 'site', 'mead_belly')
            else:
                wake(f, 'fight')
            for _ in range(40 if jump else 130):
                f.tick(.1)
                f.unseen, f.panel = [0, 0], [None, None]
                frames.append([f.view(0)['trip']['mead'], [list(p['pos']) for p in f.players]])
            return frames
        plays = dict(right=play((60, 25)), below=play((53, 31)), jump=play((33, 25), True), beside=play((31, 22), True))
        g = game('windmill_meadow', ((50, 24), (52, 24)))
        g.field.flags['meadow_met'] = '1'
        g.field.tide_story['active'] = True
        got = draw(g, """
          const M=await import(url+'maps/windmill_meadow_story.js'), res={}
          for(const [name,frames] of Object.entries(D.plays)) for(const size of [[450,253],[360,270]]) {
            now+=30; const n={frames:0,two:0,face:0,out:0}
            frames.slice(0,-1).forEach(([mead,from],k)=>{ for(const v of D.view) v.scene.trip.mead=structuredClone(mead)
              for(let q=0;q<3;q++) {
                const at=from.map((p,i)=>p.map((v,j)=>v+(frames[k+1][1][i][j]-v)*q/3)); now+=1/60; couch(at,{size},1); now+=1/60
                if(k<14 || !mead.crowd && (name==="below" || name==="right")) continue  // afterwards it is an ordinary picture
                const v=[0,1].map(i=>({...W.viewOf(i)})), m=D.view[0].scene.trip.mead, [x,y]=M.faceNow(m,now), s={scene:{trip:{mead:m}},players:[{},{}]}
                const holds=(v,[a,b,c,d])=>a>=v.x&&b>=v.y&&c<=v.x+v.w&&d<=v.y+v.h
                n.frames++; n.two+=v[0].x!==v[1].x||v[0].y!==v[1].y; n.face+=holds(v[0],[x-24,y-26,x+24,y+18])
                n.out+=!at.every(([a,b],i)=>{ const h=b-(name==='right'||name==='below'?0:M.lift(s,i,now)); return holds(v[i],[a-10,h-40,a+10,h]) }) } })
            res[name+size[0]]=n }
          out(res)""", lambda data: data.update(plays=plays))
        for size in ('450', '360'):
            right, below, jump, beside = (got[k+size] for k in ('right', 'below', 'jump', 'beside'))
            self.assertEqual([0, right['frames'], 0], [right['two'], right['face'], right['out']], got)
            self.assertEqual([0, below['frames'], 0], [below['two'], below['face'], below['out']], got)
            self.assertLess(jump['out'], 5, got)
            self.assertEqual([0, 0], [beside['two'], beside['out']], got)

    def test_who_runs_on_to_the_ranch_leaves_the_picture_of_the_meadow_behind(self):
        """Snorlax still walks when both go through the gate: the next map begins where they stand."""
        from picture import draw, game  # they start a whole server
        from stories.meadow_data import RANCH
        from transport.static_data import DATA
        g, there = game('windmill_meadow', ((50, 24), (52, 24))), game('ranch', ((5, 20), (7, 20)))
        g.field.flags['meadow_met'] = '1'
        g.field.tide_story['active'] = True
        at = [[list(center(x, y)) for x, y in pair] for pair in (((61, 24), (62, 25)), ((5, 20), (7, 20)))]

        def change(data):
            data.update(at=at, ranch=[there.view(i) for i in (0, 1)], zone=RANCH, ground=DATA['region-%d.json' % RANCH])
        got = draw(g, """
          const at=D.at, mead={...D.view[0].scene.trip.mead,crowd:[0,1],move:{way:'bread',phase:'leave',at:now-2,n:4,lead:0,both:true},walk:{at:now,speed:58,path:[[1300,596],[1000,560]]}}
          for(const v of D.view) v.scene.trip.mead={...mead,now}
          couch(at[0],{},60)
          const one=W.viewOf(0).x===W.viewOf(1).x, before=W.viewOf(0).x
          for(const i of [0,1]) W.enterRegion(D.zone,D.ground,i)
          D.view=D.ranch
          for(const v of D.view) v.scene.trip={...v.scene.trip,mead:{...mead,now}}
          const views=[]
          for(let n=0;n<40;n++) { couch(at[1],{},1); views.push([0,1].map(i=>W.viewOf(i).x)) }
          out([one,before,views])""", change)
        self.assertTrue(got[0])
        self.assertGreater(got[1], 600)
        self.assertEqual([[0, 0]]*40, got[2])

    def test_the_one_picture_ends_at_once_with_a_battle_or_without_the_friend(self):
        got = node("""
          const start=t=>{ S.noPicture(); let far; for(let k=0;k<150;k++) far=S.step({mead:mead(t+k/50,{crowd:[0,1],move:{way:'fight',phase:'show',at:t-1,n:4,lead:0,both:true}})},[[1212,600],[1300,850]],[[1212,600],[1300,850]],450,253,t+k/50); return [far>1.1,S.onePicture()?.k] }
          const out=[start(100)]; S.noPicture(); out.push(S.onePicture())
          out.push(start(200)); S.step({mead:null},[[1212,600],[1300,850]],[[1212,600],[1300,850]],450,253,203); out.push(S.onePicture())
          console.log(JSON.stringify(out))""")
        self.assertEqual([[True, 1], None, [True, 1], None], got)

    def test_who_wakes_it_alone_sees_it_in_their_half(self):
        got = node('''
          const {halves,splitCamera}=await import(URL_CAMERA), out=[]; let t=100
          const w=640,h=360, inside=(u,v)=>[Math.max(0,Math.min(1536-w,u-w/2)),Math.max(0,Math.min(1152-h,v-h/2))]
          for(const friend of [[300,700],[800,300],[1250,1000],[760,580]]) for(const seat of [0,1]) for(const phase of ['hands','show']) for(const back of [0,40]) {
            t+=9; let at, me
            for(let k=0;k<90;k++) { t+=1/30; me=[1252-back*k/90,612]; const P=seat?[friend,me]:[me,friend]
              const c=splitCamera(P[seat],P[1-seat],w,h), m=mead(t,{move:{way:'flute',phase,at:t-1,n:1,lead:seat,both:true}})
              const [u,v]=S.camera({mead:m},seat,c.cx,c.cy,w,h,t,[me],[...me,Math.abs(c.ux),-c.ux,-c.uy]), f=S.faceNow(m,t); at=[inside(u,v),halves(P,w,h,inside)[seat].half,f] }
            const [[x,y],half,face]=at, on=([a,b])=>half.every((p,i)=>{ const q=half[(i+1)%half.length]; return (q[0]-p[0])*(b-y-p[1])-(q[1]-p[1])*(a-x-p[0])>=0 })||half.every((p,i)=>{ const q=half[(i+1)%half.length]; return (q[0]-p[0])*(b-y-p[1])-(q[1]-p[1])*(a-x-p[0])<=0 })
            out.push([on([me[0],me[1]-4])&&on([me[0],me[1]-34]), on(face)&&(phase==='hands'||on([face[0],face[1]-26]))]) }
          console.log(JSON.stringify(out))'''.replace('URL_CAMERA', repr(CAMERA)))
        self.assertEqual([[True, True]]*len(got), got)

    def test_the_line_does_not_run_through_its_face(self):
        """The friend stands anywhere above, while it sits, gets up and walks away."""
        got = node('''
          const {halves,splitCamera}=await import(URL_CAMERA), {arrange}=await import(URL_SPLIT), out=[]; let t=100
          const w=640,h=360, inside=(u,v)=>[Math.max(0,Math.min(1536-w,u-w/2)),Math.max(0,Math.min(1152-h,v-h/2))]
          const corner=(u,v,low=0)=>[Math.max(0,Math.min(1536-w,u)),Math.max(0,Math.min(1152-h+low,v))]
          for(let fx=950;fx<=1500;fx+=50) for(const fy of [200,348]) for(const seat of [0,1]) for(const way of ['bread','fight']) for(const walks of [false,true]) for(const kept of [true,false]) {
            const me=[1212,walks?636:612], friend=[fx,fy], P=seat?[friend,me]:[me,friend], at=t+.1; t+=9; let V, m
            for(let k=0;k<90;k++) { t+=1/30; const cs=[0,1].map(i=>splitCamera(P[i],P[1-i],w,h)), lone=Math.abs(cs[0].ux)
              m=mead(t,walks?{walk:{at,speed:0,path:[[1340,595],[1300,596]]},move:{way,phase:'leave',at,n:4,lead:seat,both:true}}:{move:{way,phase:'show',at:t-1-k/15,n:4,lead:seat,both:true}})
              const parts=halves(P,w,h,inside,cs.map((c,i)=>S.camera({mead:m},i,c.cx,c.cy,w,h,t,[P[i]],[...P[i],lone])))
              V=arrange({t,w,h,parts,corner,people:P.map(at=>({at})),can:false,things:kept?S.faceBoxes({mead:m},P,t):[[],[]]}) }
            const [x,y]=V.at[seat], f=S.faceNow(m,t), sign=seat?1:-1, far=([a,b])=>((a-x-w/2)*V.u[0]+(b-y-h/2)*V.u[1]-V.off)*sign
            const [p,q]=V.at[1-seat], other=-((friend[0]-p-w/2)*V.u[0]+(friend[1]-q-h/2)*V.u[1]-V.off)*sign
            out.push([kept,fx,fy,seat,way,walks,Math.round(Math.min(far([f[0]-14,f[1]-14]),far([f[0]+14,f[1]-14]))),Math.round(far([me[0],me[1]-30])),Math.round(other),Math.round(y+h-me[1])]) }
          console.log(JSON.stringify(out))'''.replace('URL_CAMERA', repr(CAMERA)).replace('URL_SPLIT', repr(CAMERA.replace('camera', 'split_view'))))
        for kept, *row in got:
            face, me, friend, floor = row[5:]
            if kept:
                self.assertGreaterEqual(min(face, me), 4, row)
                self.assertGreaterEqual(friend, 20, row)
                self.assertGreaterEqual(floor, 8, row)
        self.assertLess(min(row[6] for row in got if not row[0]), 0)  # it did without

    def test_its_face_stays_with_whoever_wakes_it(self):
        """The friend may be nearer for a moment: the line would jump to the other side and back."""
        got = node('''
          const out=[], at=[[1212,636],[1380,420]], move=lead=>({mead:mead(t,{move:{way:'bread',phase:'show',at:t-1,n:4,lead,both:true}})}); let t=9
          for(const lead of [0,1]) for(const P of [at,[at[1],at[0]],[lead?at[0]:null,lead?null:at[0]],[[200,200],[200,200]]]) t+=2, out.push(S.faceBoxes(move(lead),P,t).map(q=>q.length))
          out.push(S.faceBoxes({mead:mead(t)},at,t).map(q=>q.length))
          console.log(JSON.stringify(out))''')
        self.assertEqual([[1, 0], [1, 0], [0, 1], [0, 0], [0, 1], [0, 1], [1, 0], [0, 0], [0, 0]], got)

    def test_the_captain_does_not_hide_the_friend_behind(self):
        got = node('''
          const open=()=>'.'.repeat(80), rows=Array.from({length:50},open), out=[]; let t=100
          for(const [dx,dy] of [[0,24],[6,40],[0,-24],[0,66],[40,24]]) for(const worn of [['bird','bird'],[null,null]]) {
            t+=9; const at=[[600,500],[600+dx,500+dy]], s={players:[{region:5},{region:5}],scene:{trip:{spots:[],mead:null}}}; let q
            for(let k=0;k<20;k++) { s.scene.trip.mead=mead(t+k/20,{worn}); q=S.room(s,at,[true,true],()=>null,rows,t+k/20) }
            out.push(Math.abs(q[0][0]-q[1][0])>=22) }
          console.log(JSON.stringify(out))''')
        self.assertEqual([True, False, True, False, True, False, False, False, True, True], got)

    def test_whoever_walks_behind_the_sleeping_snorlax_shows_through(self):
        got = node('''
          const seen=[]
          for(const nap of ['fight','bread','flute','lullaby']) { const o=[]
            for(const [x,y] of [[1224,690],[684,475],[1308,331],[228,739]]) S.draw(art,c,o,{mead:mead(9,{nap})},{x:x-320,y:y-180,w:640,h:360},[[x,y],[x,y]],9,(...a)=>seen.push([nap,...a.slice(4)])) }
          console.log(JSON.stringify(seen))''')
        self.assertEqual({'fight', 'bread', 'flute', 'lullaby'}, {q[0] for q in got})
        self.assertTrue(all(w > 60 and h > 40 for _, w, h in got), got)

    def test_no_family_walks_on_the_water(self):
        walks = node("""
          const m=(await import(new URL('./windmill_meadow.js',%s))).default, out=[], no=()=>null
          m.critters({family:(f,path)=>out.push([f,path]),still:no,drift:no,flock:no,crab:no})
          console.log(JSON.stringify(out))""" % json.dumps(STORY.as_uri()))
        rows = MAPS[MEADOW]['rows']
        for form, path in walks:
            if form == 'butterfree':
                continue
            for (a, b), (u, v) in zip(path, path[1:]):
                for k in range(41):
                    x, y = a+(u-a)*k/40, b+(v-b)*k/40
                    self.assertNotEqual('~', rows[int(y+.7)][int(x+.5)], (form, x, y))

    def test_the_two_join_in_what_the_villagers_show_them(self):
        got = node('''
          Object.assign(art,{wearColors:()=>({skin:'#fff'})})
          const at=[[1200,590],[1224,590]], out={}
          for(const [kind,who] of [['wind','mead_pu'],['straw','mead_duo'],['bird','mead_maili'],['spin','road_trainer_xiaoshu']]) for(const a of [.1,.6,1.3,2,3.5]) {
            const worn=kind==='wind'||kind==='spin'?[null,null]:[kind,kind], t=100
            const s={solo:false,players:[{region:5},{region:5}],scene:{trip:{spots:[{id:who,x:52,y:24}],mead:{now:t,worn,fx:[[1,kind,t-a,0,who]]}}}}
            const o=[]; drawn.length=0; S.draw(art,c,o,s.scene.trip,view,at,t); const flies=o.length
            const both=[0,1].map(i=>{ const h=S.holds(art,c,s,i,at,0,null,t); h?.under?.(art); h?.over?.(art); return h&&(h.hands||[]).filter(Boolean) })
            const walks=S.holds(art,c,s,0,at,0,3,t)
            out[kind+a]=[both,flies,S.nameLift(s,0,t),walks]
          }
          console.log(JSON.stringify(out))''')
        for key, (hands, flies, lift, walks) in got.items():
            kind, a = key.rstrip('.0123456789'), float(key.lstrip('abcdefghijklmnopqrstuvwxyz'))
            over = a > {'bird': 1.6, 'spin': 4}.get(kind, 3)
            self.assertEqual([over, over], [h is None for h in hands], key)
            self.assertIsNone(walks)  # whoever walks off has the hands free
            self.assertFalse([q for h in hands if h for q in h], key)  # turning, hopping and waiting: no arms
            self.assertEqual(2 if kind != 'wind' and (kind, a) in (('straw', .6), ('bird', 1.3)) else 0, flies, key)
            landed = kind in ('straw', 'bird') and a >= (.95 if kind == 'straw' else 1.5)
            self.assertEqual({'straw': 9, 'bird': 22}.get(kind) if landed else 0, lift, key)  # the name makes room

    def test_sounds_go_on_after_a_restart_of_the_server(self):
        got = node('''
          const st=(now,fx)=>({solo:true,players:[{pos:[1300,600],region:5},{pos:[1300,600],region:5}],scene:{trip:{mead:{now,fx}}}}), out=[]
          const hear=(id,now)=>S.sounds(st(now,[[id,'pat',now,0,'']]),0).filter(q=>q[0]==='bump').length
          for(let k=1;k<=5;k++)out.push(hear(k,10+k*2))
          out.push(hear(5,20)); S.sounds(st(30,[]),0)
          for(let k=1;k<=3;k++)out.push(hear(k,30+k*2))
          console.log(JSON.stringify(out))''')
        self.assertEqual([1]*5+[0]+[1]*3, got)  # the same sound twice stays silent

    def test_the_button_says_sing_and_not_boss(self):
        from test_meadow_story import game, lead, run
        f = game()
        run(f, 9)
        spot = lambda: next(s for s in f.trip_view(0)['spots'] if s['id'] == 'road')
        boss = spot()
        lead(f, 'jigglypuff')
        run(f, .3)
        song = spot()
        self.assertEqual('唱首歌', str(song['verb']))
        self.assertTrue(boss['difficulty'] and song['difficulty'])
        out = subprocess.run(['node', '--input-type=module', '-e', '''
          globalThis.document={documentElement:{lang:'zh',classList:{contains:()=>false},hasAttribute:()=>false},querySelector:()=>null,getElementById:()=>null}
          globalThis.localStorage={getItem:()=>null};globalThis.location={search:''}
          const n=await import(%s);console.log(JSON.stringify([%s].map(d=>n.gradeOf(d)??null)))''' % (
              json.dumps((STORY.parents[1] / 'field/nearby.js').as_uri()),
              ','.join(json.dumps(dict(verb=str(s.get('verb') or ''), difficulty=s['difficulty'])) for s in (boss, song)))],
            capture_output=True, text=True, check=True)
        self.assertEqual([boss['difficulty'], None], json.loads(out.stdout))

    def test_the_second_seat_hears_its_scene_while_the_first_is_busy(self):
        got = node('''
          let n=0, t=10; document.documentElement.hasAttribute=()=>true
          const play=(me,first)=>{t+=5; const s={solo:false,players:[{pos:[1300,600],region:5,onMap:true,...first},{pos:[1300,600],region:5,onMap:true}],
            scene:{trip:{mead:{now:t,fx:[[++n,'roll',t,0,'']]}}}}; return [S.sounds(s,me).length,s]}
          const busy={onMap:false}, out=[play(0,{})[0],play(1,{})[0],play(1,busy)[0],play(1,{region:4})[0],play(1,{offline:true})[0]]
          const [,s]=play(1,{}); s.players[0].onMap=false; out.push(S.sounds(s,1).length)
          const far=play(1,{onMap:false,pos:[1300,600]})[1]; far.players[1].pos=[300,190]; far.scene.trip.mead.fx=[[++n,'roll',t,0,'']]
          out.push(S.sounds(far,1).length); console.log(JSON.stringify(out))''')
        # One page at a time; what it kept silent about does not sound late; busy ears do not count.
        self.assertEqual([1, 0, 1, 1, 1, 0, 0], got)

    def test_the_server_says_who_is_on_the_map(self):
        from rooms.session import Adventure
        from test_meadow_story import game
        room = Adventure()
        room.field = f = game()
        room.players, room.kind = f.players, 'field'
        on_map = lambda: [p['onMap'] for p in room.view(1)['players']]
        self.assertEqual([True, True], on_map())
        f.players[1]['pos'] = [300, 190]
        f.begin_trial(0, 'road', False)
        self.assertEqual([False, True], on_map())
        f.finish_trial(f.fights[0], 'B')  # reading the result
        self.assertEqual([False, True], on_map())
        f.close_result(0)
        self.assertEqual([True, True], on_map())

    def test_sounds_fade_with_the_distance(self):
        got = node('''
          let n=0, t=10; const at={near:[1300,600],away:[1000,600],far:[300,190]}
          const loud=(kind,me,mine,other,couch=false,seat=0,z=5)=>{t+=5; document.documentElement.hasAttribute=()=>couch
            const s={solo:false,players:[],scene:{trip:{mead:{now:t,fx:[[++n,kind,t,seat,'']]}}}}
            s.players[me]={pos:at[mine],region:5}; s.players[1-me]={pos:at[other],region:z}
            return S.sounds(s,me).map(q=>q[1].volume)[0]??0}
          console.log(JSON.stringify([loud('roll',0,'near','far'),loud('roll',1,'away','near'),loud('roll',1,'far','near'),
            loud('roll',0,'far','near',true),loud('bird',0,'far','near',false,0),loud('bird',1,'near','far',false,0)]))''')
        near, away, far, couch, own, others = got
        self.assertEqual(1, near)
        self.assertTrue(0 < away < 1)
        self.assertEqual(0, far)
        self.assertEqual(1, couch)  # one screen for two: the closer one counts
        self.assertEqual([1, 0], [own, others])  # a whistle comes from whoever whistles

    def test_a_friend_who_helps_hops(self):
        got = node('''
          const at=seat=>S.lift({players:[{region:5},{region:5}],scene:{trip:{mead:mead(10,{fx:[[1,'help',9.8,1,'flute']],move:{way:'flute',phase:'hands',at:9.6,n:2,lead:0,both:true}})}}},seat,100)>3
          console.log(JSON.stringify([at(1),at(0)]))''')
        self.assertEqual([True, False], got)

    def test_the_captain_is_in_one_place_only(self):
        got = node('''
          const boy=doing=>[{id:'mead_maili',mead:'mead_maili',doing,trainer:2,outfit:'fisher',x:50,y:24,px:1212,py:588,face:0}]
          const birds=(doing,worn)=>{drawn.length=0;frame({mead:mead(10,{worn:[worn,null],gone:true}),spots:boy(doing)},100);return drawn.length}
          console.log(JSON.stringify([birds('scare',null),birds('scare','bird'),birds('wet',null)]))''')
        self.assertEqual([5, 4, 2], got)  # in the rain two of them look out from under his hat

    def test_nothing_written_covers_the_face_and_the_belly_of_snorlax(self):
        got = node('''
          const L=await import(%s), hit=(a,b)=>a[0]<b[2]&&a[2]>b[0]&&a[1]<b[3]&&a[3]>b[1], out=[]
          for(const state of [{},{nap:'bread'},{nap:'bread',up:true},{nap:'flute'}]) for(const dx of [-90,-60,0,60]) {
            const home={bread:[28,19],flute:[54,13]}[state.nap], [x,y]=home?[home[0]*24+12+dx,home[1]*24+45]:[1370+dx,625]
            const view={x:x-300,y:y-200,w:640,h:360}, feet=[[x,y],[x+22,y]]
            const trip={mead:mead(10,{crumbs:true,...state,says:[['A',9.5,'原来你在这里睡觉呀，好大的肚子！']]}),spots:[]}
            L.begin(0,0,view,100+out.length,[]); const o=[]; S.draw(art,c,o,trip,view,feet,100)
            const body=L.taken().slice(), [said]=L.placeHints(c,[{text:'F 拍一拍\\n卡比兽',x,y,up:0,tag:true,color:'#fff'},null],9)
            const hint=L.taken().at(-1); S.overlay(art,c,{scene:{trip}},view,feet,100)
            const bubble=L.taken().at(-1)
            out.push([body.length,body.some(b=>hit(b,hint)),body.some(b=>hit(b,bubble)),bubble!==hint&&!hit(bubble,hint)])
          }
          console.log(JSON.stringify(out))''' % json.dumps((STORY.parents[1]/'world/labels.js').as_uri()))
        self.assertEqual([[2, False, False, True]]*16, got)

    def test_a_frame_makes_no_new_canvas_once_the_pictures_are_painted(self):
        got = node('''
          const states=[{crumbs:true},{crumbs:true,shove:[10,null]},{crumbs:true,move:{way:'bread',phase:'hands',at:10,n:2,lead:0,both:true}},
            {move:{way:'flute',phase:'show',at:10,n:4,lead:0,both:true}},{move:{way:'fight',phase:'show',at:10,n:0,lead:0,both:true}},{nap:'bread'},{nap:'flute',up:true}]
          const walk=()=>{for(const s of states)for(let k=0;k<300;k++)frame({mead:mead(10+k/30,s),spots:[]},100+k/30)}
          walk(); const first=canvases, a=performance.now(); walk()
          console.log(JSON.stringify([first,canvases-first,(performance.now()-a)/(300*states.length)]))''')
        self.assertLess(got[0], 90)
        self.assertEqual(0, got[1])
        self.assertLess(got[2], 1)  # milliseconds of script for one frame


if __name__ == '__main__':
    unittest.main()
