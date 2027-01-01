"""Hints, bubbles and the text box never cover a face, the thing in use or each other
(web/world/labels.js, web/field/toast_place.js); the camera leaves the buttons of the page
(web/world/free_room.js); who is behind a house shows through it (web/world/reveal.js)."""
import json
import subprocess
import unittest
from pathlib import Path

from field.catalog import WORLD
from world.regions import GATES, MAPS

WEB = Path(__file__).parents[1]/'web'
SETUP = """
const url=%s, L=await import(url+'world/labels.js'), B=await import(url+'world/bond.js'), F=await import(url+'world/free_room.js')
const R=await import(url+'world/reveal.js'), T=await import(url+'field/toast_place.js'), O=await import(url+'world/overlays.js')
const drawn=[]
const c={font:'',measureText:s=>({width:[...s].reduce((n,x)=>n+(x>'\\u2fff'?10:5),0)}),save(){},restore(){},beginPath(){},fill(){},moveTo(){},lineTo(){},quadraticCurveTo(){},translate(){},scale(){},roundRect(x,y,w,h){drawn.push([x,y,x+w,y+h])},fillText(s){drawn.push(s)}}
const hit=(a,b)=>a[0]<b[2]&&a[2]>b[0]&&a[1]<b[3]&&a[3]>b[1]
const out=v=>console.log(JSON.stringify(v))
"""


def node(body):
    script = SETUP % json.dumps(WEB.as_uri()+'/')+body
    # Through standard input: Linux allows only 128 KB for one argument.
    out = subprocess.run(['node', '--input-type=module', '-'], input=script, capture_output=True, text=True, timeout=30)
    if out.stderr:
        raise AssertionError(out.stderr)
    return json.loads(out.stdout)


class Labels(unittest.TestCase):
    PAIR = """
      const view={x:0,y:0,w:400,h:260}
      // two trainers, what they use, and the hints with their boxes
      const scene=(texts,xs,thing,size)=>{
        L.begin(0,'both',view,performance.now(),[])
        const rows=xs.map((x,i)=>texts[i]&&{text:texts[i],x,y:150,up:0,tag:true,color:'#fff'}), keep=xs.flatMap(x=>L.person(x,150,0,14))
        keep.forEach(L.keepFree); if(thing){keep.push(thing);L.keepFree(thing)}
        const said=L.placeHints(c,rows,size), boxes=L.taken().slice(keep.length)
        return {said,boxes,keep}
      }
    """

    def test_two_different_hints_cover_neither_each_other_nor_faces_nor_the_thing(self):
        got = node(self.PAIR+"""
          const all=[]
          for(const size of [9,12]) for(const gap of [24,40,60]) for(const thing of [null,[170,80,240,118]]) {
            const {boxes,keep}=scene(['F 起身\\n面包房的小桌','K 坐下\\n面包房的小桌'],[200,200+gap],thing,size)
            all.push([boxes.length,hit(...boxes),boxes.some(b=>keep.some(k=>hit(b,k)))])
          }
          out(all)""")
        self.assertEqual([[2, False, False]]*12, got)

    def test_a_hint_leaves_the_words_and_the_face_of_somebody_in_a_house_alone(self):
        got = node("""
          const H=await import(url+'rooms/homes.js'), view={x:0,y:0,w:400,h:260}, all=[]
          const art={bake:()=>({}),dressed:()=>({}),hero(){},loadWild(){}}, g=new Proxy({},{get:(_,k)=>k==='measureText'?c.measureText:()=>{},set:()=>true})
          const says=[['who','「一夜长大，不用等待！……咦，它们怎么都不看镜子，只看着你们？」']]
          for(const x of [150,204,260]) {
            L.begin(0,'both',view,performance.now(),[])
            const s={players:[{region:0}],scene:{trip:{homes:{t:1,acts:{},says},spots:[{id:'who',home:1,outfit:'a',trainer:1,x:8,y:7}]}}}
            H.drawHome(art,g,[],'none',0,s,[[x,130]],1,{},view)
            const keep=L.taken().slice(); L.person(x,130,0,14).forEach(L.keepFree)
            L.placeHints(c,[{text:'F 站上去\\n左边的脚印',x,y:130,up:0,tag:true,color:'#fff'},null],9)
            all.push([keep.length,keep.some(k=>hit(k,L.taken().at(-1)))])
          }
          out(all)""")
        self.assertEqual([[2, False]]*3, got)

    def test_the_guide_of_the_showroom_speaks_from_below_while_somebody_stands_at_the_mirror(self):
        """Her words leave both trainers, both partners and the mirror free, at every size of the view."""
        got = node("""
          const H=await import(url+'rooms/homes.js'), all=[]
          const art={bake:()=>({}),dressed:()=>({}),hero(){},loadWild(){}}, g=new Proxy({},{get:(_,k)=>k==='measureText'?c.measureText:()=>{},set:()=>true})
          const says=[['sprout_guide','「一夜长大，不用等待！……咦，它们怎么都不看镜子，只看着你们？」']]
          for(const view of [{x:0,y:0,w:360,h:290},{x:40,y:60,w:220,h:230}]) for(const sprout of [{show:[1,[]],pads:[0,1]},{show:null,pads:[0,-1]},{show:null,pads:[-1,-1]}]) {
            L.begin(0,'both',view,performance.now(),[])
            const s={players:[{region:0}],scene:{trip:{sprout,homes:{t:1,acts:{},says},spots:[{id:'sprout_guide',home:1,outfit:'a',trainer:1,x:11,y:9}]}}}
            H.drawHome(art,g,[],'none',0,s,[],1,{},view)
            const box=L.taken().at(-1); all.push([box[1]>9*24+20,box[3]<=view.y+view.h])
          }
          out(all)""")
        self.assertEqual([[True, True], [True, True], [False, True]]*2, got)

    def test_a_bubble_at_the_edge_of_a_view_lies_beside_or_below_but_never_over_the_face(self):
        got = node("""
          const view={x:0,y:0,w:400,h:260}, seen=[]
          for(const half of [null,[[0,0],[400,0],[400,60],[0,200]]]) for(let y=36;y<130;y+=7) for(const x of [30,120,200,300,372]) {
            const face=L.person(x,y); if(half && y>150-x*.35) continue
            L.begin(0,0,view,seen.length*9,[],half); face.forEach(L.keepFree)
            const [u,v]=L.above('leader',x,y-40,120,32), box=[u,v,u+120,v+32]
            seen.push(face.some(k=>hit(box,k)) || u<0 || v<0 || u+120>400)
          }
          out([seen.length>60,seen.filter(Boolean).length])""")
        self.assertEqual([True, 0], got)

    def test_a_hint_leaves_the_face_of_a_partner(self):
        got = node("""
          const view={x:0,y:0,w:400,h:260}, out1=[]
          const run=(t,px,py)=>{ L.begin(0,0,view,t,[]); L.person(200,150).forEach(L.keepFree); const pet=L.partner(px,py); pet.forEach(L.keepFree)
            L.placeHints(c,[{text:'F 挑战\\n风铃',x:200,y:150,up:0},null],9); return hit(L.taken().at(-1),pet[1]) }
          for(const [x,y] of [[200,118],[200,176],[225,130],[172,150]]) out1.push(run(1+out1.length*9,x,y))
          let t=60; run(t,300,150); for(let n=1;n<60;n++) out1[4]=run(t+n/60,200,118)
          out(out1)""")
        self.assertEqual([False]*5, got)

    def test_a_kept_hint_asks_about_the_speech_only_now_and_then_but_at_once_for_new_words(self):
        got = node("""
          let asked=0; const about=text=>text&&Object.assign(()=>{asked++;return 0},{about:text})
          const run=(t,text)=>{asked=0;L.begin(0,0,{x:0,y:0,w:400,h:260},t,[]);L.placeHints(c,[{text:'F 坐下\\n长椅',x:200,y:150,up:0,crowds:about(text)},null],9);return asked}
          let t=10, sum=0; const first=run(t,'甲')
          for(let n=1;n<=60;n++) sum+=run(t+n/60,'甲')
          out([first>0,sum<=6,run(t+1.01,'乙')>0,run(t+1.02,null)])""")
        self.assertEqual([True, True, True, 0], got)
    def test_hints_leave_the_face_of_a_shopkeeper_free(self):
        """Two customers side by side at a counter, the keeper right behind it."""
        got = node("""
          L.begin(0,'both',{x:0,y:0,w:312,h:240},1,[])
          const keeper=L.person(200,130)
          for(const box of [...L.person(190,172,0,14),...L.person(214,172,0,14),...keeper]) L.keepFree(box)
          const said=L.placeHints(c,[{text:'F 对话\\n面团',x:190,y:172,up:0,tag:true,id:1},{text:'K 买东西\\n柜台',x:214,y:172,up:0,tag:true,id:2}],9)
          out(L.taken().slice(-2).map(box=>hit(box,keeper[0])))""")
        self.assertEqual([False, False], got)

    def test_a_hint_below_leaves_what_stands_above_free(self):
        """A door above, water below or a large creature at hand: under the feet first, and still there
        when somebody else's hint has taken that place."""
        got = node("""
          const row=(x,below,key='F')=>({text:key+' 查看\\n灯塔下的电龙',x,y:150,up:0,tag:true,id:key,below}), boxes=(...rows)=>{
            L.begin(0,0,{x:0,y:0,w:400,h:260},performance.now()+boxes.n++*9,[]); L.placeHints(c,rows,9); return L.taken() }
          boxes.n=1
          const [free]=boxes(row(200,false),null), [under]=boxes(row(200,true),null), two=boxes(row(200,true),row(224,true,'K'))
          out([free[3]<150,under[1]>150,two.every(b=>b[1]>150),hit(...two)])""")
        self.assertEqual([True, True, True, False], got)

    def test_a_hint_goes_over_whom_it_is_about_before_it_goes_far_below(self):
        """A friend stands right under the feet, so there is no place there."""
        got = node("""
          const run=head=>{ L.begin(0,0,{x:0,y:0,w:400,h:260},performance.now()+run.n++*9,[])
            L.person(200,110,0,14).forEach(L.keepFree); L.keepFree([140,105,260,170]); L.keepFree([125,59,155,99])
            L.placeHints(c,[{text:'K 对话\\n浮伯',x:200,y:110,up:0,tag:true,id:1,below:true,head},null],9); return L.taken().at(-1) }
          run.n=1
          const far=run(null), over=run([140,57])
          out([far[1]>170,over[3]<=57,over[0]<140 && over[2]>140])""")
        self.assertEqual([True, True, True], got)

    def test_the_prompts_of_two_people_stand_each_at_its_own_person(self):
        """One of the two brothers of Starfall Lake stands above the trainers, the other one below."""
        got = node("""
          L.begin(0,0,{x:0,y:0,w:400,h:300},performance.now(),[])
          L.person(180,130,0,14).forEach(L.keepFree); L.person(204,130,0,14).forEach(L.keepFree)
          const up=[150,115], low=[230,165]; for(const [u,v] of [up,low]) L.keepFree([u-15,v-40,u+15,v+4])
          const row=(key,x,who,below)=>({text:key+' 对话\\n'+(who===up?'浮伯':'沉叔'),x,y:130,up:0,tag:true,id:key,below,head:[who[0],who[1]-42]})
          const near=(q,who)=>Math.hypot(q.x-who[0],q.y-who[1]+20)
          const [f,k]=L.placeHints(c,[row('F',180,low,false),row('K',204,up,true)],9)
          out([near(f,low)<near(f,up),near(k,up)<near(k,low),hit(...L.taken().slice(-2))])""")
        self.assertEqual([True, True, False], got)

    def test_a_hint_keeps_off_a_house_and_a_bubble_does_not(self):
        """Before a house: under the feet, also when one walks up to it; over the head again behind it."""
        got = node("""
          let t=performance.now()
          const at=(feet,more=[])=>{ L.begin(0,0,{x:0,y:0,w:400,h:300},t+=.6,[]); L.person(132,feet,0,14).forEach(L.keepFree); more.forEach(L.keepFree); L.building([80,40,190,140])
            L.placeHints(c,[{text:'F 对话\\n石花',x:132,y:feet,up:0,tag:true,id:1},null],9); return L.taken().at(-1) }
          const free=q=>!hit(q,[80,40,190,140]), out1=[]
          for(const feet of [260,240,220,190,170,150,146]) out1.push(free(at(feet)))
          const over=at(260)[3]<260, wall=at(150,[[0,154,400,300]])
          const two=[150,150].map(feet=>{ L.begin(0,0,{x:0,y:0,w:400,h:300},t+=.6,[]); L.person(132,feet,0,14).forEach(L.keepFree); L.building([80,40,190,140]); L.building([60,168,200,290])
            L.placeHints(c,[{text:'F 对话\\n石花',x:132,y:feet,up:0,tag:true,id:1},null],9); return L.taken().at(-1)[1]>feet })
          L.begin(0,0,{x:0,y:0,w:400,h:300},t+=9,[]); L.building([80,40,190,140]); const bubble=L.above('b',132,120,60,20)
          out([out1,over,wall[3]<150,bubble[1],two])""")
        self.assertEqual([[True]*7, True, True, 100, [True, True]], got)

    def test_the_hint_at_a_door_is_under_the_feet_wherever_one_stops(self):
        """Walking up to the house one stops above the middle of the door cell (5,4) or below it."""
        got = node("""
          const at=feet=>{ const front=L.houseFront([5,4],feet); if(!front) return null
            L.begin(0,0,{x:0,y:0,w:400,h:260},performance.now()+feet*9,[]); L.keepFree(front)
            L.placeHints(c,[{text:'E 进门\\n船底屋',x:132,y:feet,up:0,tag:true,id:1,below:true},null],9)
            return L.taken().at(-1)[1]>feet }
          out([90,97,101,108,115,126].map(at))""")
        self.assertEqual([None, True, True, True, True, True], got)

    def test_a_partner_behind_does_not_send_the_hint_at_a_door_to_the_roof(self):
        """It walks up right behind and stops, near or not so near; and a friend who passes below."""
        got = node("""
          let t=performance.now(); const feet=150, tops=[]
          const show=(...boxes)=>{ L.begin(0,0,{x:0,y:0,w:400,h:260},t+=.1,[]); L.person(132,feet,0,14).forEach(L.keepFree); L.keepFree(L.houseFront([5,5],feet)); boxes.forEach(L.keepFree)
            L.placeHints(c,[{text:'E 进门\\n船底屋',x:132,y:feet,up:0,tag:true,id:1,below:true},null],9); return L.taken().at(-1)[1]>feet }
          for(const gap of [70,50,40,26,12,26,40,50]) tops.push(show(L.partner(132,feet+gap)))
          const wall=[0,feet+4,400,260]; tops.push(show(wall),show())
          out(tops)""")
        self.assertEqual([True]*8+[False, True], got)

    DOOR = """
      const feet=150, sign=[104,feet-70,160,feet-54,L.FACE]
      let t=performance.now()
      // The box of the hint at a door for somebody at (132, feet); still: who stands there, by their feet.
      const at=(boxes=[],still=[])=>{ L.begin(0,0,{x:0,y:0,w:400,h:260},t+=.1,[]); L.person(132,feet,0,14).forEach(L.keepFree)
        L.keepFree(L.houseFront([5,5],feet)); L.keepFree(sign); boxes.forEach(L.keepFree); still.forEach(p=>L.standing(...p))
        L.placeHints(c,[{text:'F 进门\\n潮汐道馆',x:132,y:feet,up:0,tag:true,id:1,below:true},null],9); return L.taken().at(-1) }
      const moves=list=>list.filter((q,i)=>i&&(q[0]!==list[i-1][0]||q[1]!==list[i-1][1])).length
    """

    def test_the_hint_at_a_door_leaves_the_face_of_a_resident_free(self):
        """Somebody stands at the lower left, the partner right behind. One step aside is enough, and the
        hint stays there when they walk on."""
        got = node(self.DOOR+"""
          const behind=L.partner(132,feet+42), who=[107,feet+33], face=[97,feet-7,117,feet+21]
          at(behind); const list=[]
          for(let n=0;n<40;n++) list.push(at(behind,[who]))
          const after=[]; for(let n=0;n<40;n++) after.push(at([...behind,L.resident(107-n,feet+33)]))
          out([list.some(q=>hit(q,face)),list[0][1]>feet,moves([...list,...after]),Math.abs(list[0][0]+list[0][2]-264)/2<40])""")
        self.assertEqual([False, True, 0, True], got)

    def test_a_friend_behind_does_not_send_the_hint_at_a_door_over_the_sign(self):
        """Wherever the friend stands behind, moving a little or not, the hint is under the feet of the first,
        off both of them and off the name of the house."""
        got = node(self.DOOR+"""
          const bad=[]; let most=0
          for(let dx=-48;dx<=48;dx+=6) for(let dy=20;dy<=60;dy+=5) {
            t+=2; const list=[]
            for(let n=0;n<40;n++) { const x=132+dx+(n%2), friend=L.person(x,feet+dy,0,14), q=at([...friend,...L.partner(x-16,feet+dy)]); list.push(q)
              if(q[1]<feet||hit(q,sign)||friend.some(f=>hit(q,f))) bad.push([dx,dy,q]) }
            most=Math.max(most,moves(list)) }
          out([bad.slice(0,5),most])""")
        self.assertEqual([], got[0])
        self.assertLessEqual(got[1], 1)

    def test_two_things_with_one_name_keep_their_own_hints(self):
        got = node("""
          const row=(x,id)=>({text:'F 查看\\n花圃',x,y:100,id})
          out([L.sameHint(row(0,{prop:0}),row(30,{prop:0})),L.sameHint(row(0,{prop:0}),row(30,{prop:1})),L.sameHint(row(0),row(30))])""")
        self.assertEqual([True, False, True], got)

    def test_a_short_text_stays_long_enough_to_be_read(self):
        got = node("""
          const zh='阁楼上还亮着。「有一颗星星动了。……哦，是渔船。」', en='The attic light is still on. “One of the stars just moved. ...Oh, it is a fishing boat.”'
          out([T.readingTime('笃笃笃。'),T.readingTime(zh),T.readingTime(en),T.readingTime(zh+zh+zh+zh)])""")
        self.assertEqual(3500, got[0])
        self.assertTrue(all(4500 < ms < 7000 for ms in got[1:3]), got)
        self.assertEqual(9000, got[3])

    def test_the_text_box_rather_covers_a_house_than_a_trainer(self):
        self.assertTrue(node("""
          const house=[0,0,300,150,1], faces=[[100,160,120,181,18],[96,155,124,167,18]]
          const top=T.bestTop([60,0,120,24],200,[house,[0,184,300,200,1],...faces]); out(top+24<=155)"""))

    def test_words_are_never_broken(self):
        got = node("""
          out([B.rowsOf(c,'“Welcome! The wool is drying outside, mind your head.”',9,117).rows,B.rowsOf(c,'欢迎！今天的Marill面包刚刚出炉，还热着呢，快来看看吧。',9,60).rows])""")
        words = '“Welcome! The wool is drying outside, mind your head.”'.split()
        self.assertEqual(words, ' '.join(got[0]).split())
        self.assertGreater(len(got[0]), 1)
        self.assertTrue(any('Marill' in row for row in got[1]), got[1])

    def test_the_text_box_keeps_clear_of_what_it_talks_about(self):
        """The flap at the wall moves while the text about the dog's bed is read (rooms.js, moves). Hints
        may still lie there."""
        got = node("""
          const view={x:0,y:0,w:400,h:260}, flap=[104,46,142,86]
          L.begin(0,0,view,1,[...L.person(180,170)])
          L.talkedAbout(flap)
          const top=T.bestTop([90,0,200,30],260,L.takenIn(0)), before=T.bestTop([90,0,200,30],260,L.taken())
          const all=L.takenByPage().length-L.taken().length
          L.begin(0,0,view,2,[])
          out([hit([90,top,290,top+30],flap),hit([90,before,290,before+30],flap),all,L.takenIn(0).length])""")
        self.assertEqual([False, True, 1, 0], got)

    def test_the_same_thing_for_both_is_said_once_with_both_keys(self):
        got = node(self.PAIR+"""
          const near=scene(['F 起身\\n跷跷板','K 起身\\n跷跷板'],[180,244],null,9), far=scene(['F 起身\\n跷跷板','K 起身\\n跷跷板'],[60,320],null,9)
          out([near.said.length,near.said[0].second.key,near.said[0].x,far.said.length])""")
        self.assertEqual([1, 'K', 212, 2], got)

    def test_a_bubble_keeps_its_place_while_the_camera_moves(self):
        got = node("""
          const at=[]
          for(let n=0;n<40;n++) {
            const view={x:n*3,y:n,w:300,h:260}, buttons=[[view.x+4,view.y+4,view.x+70,view.y+70],[view.x+180,view.y+70,view.x+296,view.y+130]]
            L.begin(1,1,view,n*.05,[...buttons,...L.person(170,160)])
            at.push(B.bubble(c,170,126,'有朵云长得像呆呆兽，我多看了一会儿。',0,view,9.5,1,'#fff',160))
          }
          const moves=at.slice(1).map((b,n)=>Math.hypot(b[0]-at[n][0],b[1]-at[n][1])).filter(d=>d>1)
          out([moves.length,at.length])""")
        self.assertLessEqual(got[0], 2, 'it only moves when a button really comes over it')

    def test_bubbles_cover_no_bodies_hints_or_each_other(self):
        got = node(self.PAIR+"""
          const bad=[]
          for(const low of [40,60,90,150]) for(const buttons of [[],[[150,0,400,70]]]) {
            L.begin(0,0,view,low,[...buttons,...L.person(180,low+30),...L.person(230,low+30)])
            const keep=L.taken().slice(), a=B.bubble(c,180,low-6,'火又灭了，木头湿湿的。',-1,view,12.5,1,'#fff',low+30), b=B.bubble(c,230,low-6,'让它试试吧。',1,view,12.5,1,'#fff',low+30)
            bad.push([hit(a,b),[a,b].some(q=>keep.some(k=>hit(q,k)))])
          }
          out(bad)""")
        self.assertEqual([[False, False]]*8, got)

    def test_the_text_box_steps_aside_when_its_whole_column_is_taken(self):
        # Large text: 1P's result lay on the key hint of 2P (t2 and t5 of the join of batch 2).
        got = node('''
          const free=(p,box,rects)=>rects.every(r=>!hit([box[0]+p[0],p[1],box[0]+p[0]+box[2],p[1]+box[3]],r)), box=[160,0,320,60]
          const column=[[200,0,460,330],[300,340,700,376],[20,400,300,460]], spare=[[200,0,460,330]], shut=[[0,0,1280,480]]
          const at=T.bestPlace(box,[1280,480],column), usual=T.bestPlace(box,[1280,480],spare)
          out([free(at,box,column)&&at[0]!==0,usual[0],T.bestPlace(box,[1280,480],shut)[0],T.bestPlace([20,0,320,60],[400,480],column)[0]])''')
        self.assertEqual([True, 0, 0, 0], got)

    def test_whoever_walks_by_does_not_push_a_text_away(self):
        got = node('''
          const view={x:0,y:0,w:400,h:260}, at=passer=>{
            L.begin(0,0,view,1,[...L.person(200,160)]); if(passer)L.keepFree(L.resident(...passer))
            return B.bubble(c,200,126,'有朵云长得像呆呆兽。',0,view,9.5,1,'#fff',160)}
          const first=at(null), kept=at([first[0]+20,first[3]]); L.begin(0,1,view,1,[])
          const fresh=(L.begin(0,1,view,1,[...L.person(200,160),L.resident(first[0]+20,first[3])]),B.bubble(c,200,126,'有朵云长得像呆呆兽。',0,view,9.5,1,'#fff',160))
          out([hit(first,kept)&&first[0]===kept[0]&&first[1]===kept[1],hit(fresh,L.resident(first[0]+20,first[3]))])''')
        self.assertEqual([True, False], got)

    def test_the_text_box_goes_where_nobody_is(self):
        got = node("""
          const free=(top,rects)=>rects.every(r=>!hit([400,top,760,top+60],r)), people=[[560,60,620,260],[640,60,700,260]]
          const tops=[T.bestTop([400,0,360,60],720,[]),T.bestTop([400,0,360,60],720,people)], phone=T.bestTop([240,0,360,60],390,[[380,120,470,230]])
          out([tops[0],free(tops[1],people),phone+60<=120||phone>=230,T.bestTop([0,0,500,60],390,[[0,0,900,900]])])""")
        self.assertEqual([115, True, True, 62], got)


class Halves(unittest.TestCase):
    """Two cameras in one frame, as in the split picture of the couch."""
    RUN = """
      const {splitCamera,halfPlane}=await import(url+'world/camera.js'), W=427,H=240
      const row=(x,y,k)=>({text:k+' 坐下\\n花边长椅',x,y,up:0,tag:true,color:'#fff'})
      let t=100
      // One frame of both halves; each says how far its own hint and bubble are from their owner.
      const frame=(a,b)=>{t+=1/60;const P=[a,b];return P.map((p,me)=>{
        const k=splitCamera(p,P[1-me],W,H), apart=k.apart>.01, view={x:k.cx-W/2,y:k.cy-H/2,w:W,h:H}, half=apart?halfPlane(W,H,-k.ux,-k.uy):null
        L.begin(me,apart?me:'both',view,t,[],half); P.forEach(q=>L.person(q[0],q[1],0,14).forEach(L.keepFree))
        const says=B.bubble(c,p[0],p[1]-41,'火又灭了'+me,0,view,9.5,1,'#fff',p[1])
        const all=L.placeHints(c,P.map((q,i)=>i===me||!apart?row(q[0],q[1],'FK'[i]):null),9), said=all[all.length>1?me:0], box=L.taken().at(-1)
        const inside=([u0,v0,u1,v1])=>!half||[[u0,v0],[u1,v0],[u0,v1],[u1,v1]].every(([u,v])=>(u-k.cx)*k.ux+(v-k.cy)*k.uy<8)
        return {far:Math.round(Math.hypot(said.x-p[0],said.y-(p[1]-30))),bubble:Math.round(Math.hypot((says[0]+says[2])/2-p[0],says[3]-(p[1]-41))),inside:inside(box)&&inside(says)}})}
    """

    def test_labels_stay_with_their_people_at_every_distance_and_back(self):
        got = node(self.RUN+"""
          const bad=[], me=[900,252], ways=[d=>[900-d,252],d=>[900,252+d],d=>[900-d*.8,252+d*.6],d=>[900+d,252-d*.3]]
          for(const way of ways) for(let n=0;n<=600;n++) {
            const d=n<300?n*2:1200-n*2, at=frame(me,way(d))
            if(d>20) for(const q of at) if(q.far>125||q.bubble>125||!q.inside) bad.push([n,way(d),at])
          }
          out(bad.slice(0,3).concat([[bad.length]]))""")
        self.assertEqual([[0]], got)

    def test_nothing_is_written_for_somebody_in_the_other_half(self):
        got = node("""
          const {halfPlane}=await import(url+'world/camera.js'), view={x:0,y:0,w:400,h:240}
          L.begin(0,0,view,1,[],halfPlane(400,240,-1,0)); const mine=[L.sees(100,150),L.sees(300,150),L.sees(-60,150),L.split()]
          const s={scene:{trip:{bond:{say:[['甲',1],['乙',2]]}}}}
          drawn.length=0;B.draw({},c,s,{me:0,pos:[[100,150],[300,150]],view,t:1,names:[1,1]});const said=drawn.filter(x=>typeof x==='string')
          L.begin(0,0,view,1,[]);out([mine,said,L.sees(300,150),L.split()])""")
        self.assertEqual([[True, False, False, True], ['甲'], True, False], got)

    def test_a_text_returns_once_its_usual_place_is_free(self):
        got = node("""
          const view={x:0,y:0,w:400,h:260}, at=[]
          for(let n=0;n<80;n++){L.begin(0,0,view,10+n*.05,n<20?[[100,60,300,130]]:[]);at.push(L.settle('q',200,150,60,14,[[170,90],[170,160]])[1])}
          out([at[0],at[19],at[79],at.filter((y,n)=>n&&y!==at[n-1]).length])""")
        self.assertEqual([160, 160, 90, 1], got)


class Camera(unittest.TestCase):
    def test_people_leave_what_the_page_covers(self):
        got = node("""
          const w=444, h=205, me=[222,106]
          const bar=[[8,8,75,46],[80,8,126,46],[131,8,175,46],[182,8,234,46]], card=[[120,18,322,84]], keys=[[350,150,440,200]]
          const big=F.wanted(427,240,[[213,125]],[[4,4,58,36],[4,40,46,52],[4,55,46,66]])
          out([F.wanted(w,h,[me],bar),F.wanted(w,h,[me],card),F.wanted(w,h,[me],keys),big])""")
        thing, card, keys, desk = got
        self.assertGreaterEqual(106+thing[1]-78, 46)  # what stands above them comes out from under the bar
        self.assertTrue(card[1] > 0 and 106+card[1]-44 >= 84 or abs(card[0]) > 90)
        self.assertEqual([[0, 0], [0, 0]], [keys, desk])

    def test_it_moves_softly(self):
        got = node("""
          const at=[];for(let n=0;n<=30;n++)at.push(F.shift('a',n*.03,444,205,[[222,106]],n<3?[]:[[120,8,322,84]])[1]);out(at)""")
        steps = [b-a for a, b in zip(got, got[1:])]
        self.assertEqual(0, got[0])
        self.assertGreater(got[-1], 10)
        self.assertLess(max(steps), 6)


class ChapterCard(unittest.TestCase):
    """web/field/card_place.js: a portrait phone, 390 x 844, showing 260 x 563 of the world."""
    RUN = """
      globalThis.document??={documentElement:{lang:'zh',classList:{contains:()=>false}}}
      const {cardTop}=await import(url+'field/card_place.js'), S=[390,844], box=[40,203,310,250]
      const run=(x,y,seen,more=[])=>cardTop(box,S,{w:260,h:563,...seen},[...L.person(x,y,0,14),...L.person(x+24,y,0,14),...more])
      const clear=(top,seen,at)=>at.every(([x,y])=>{const k=1.5, a=(y-40-seen.y)*k, b=(y-seen.y)*k; return top+250<=a || top>=b})
    """

    def test_it_makes_way_for_the_trainers(self):
        got = node(self.RUN+"""
          const seen={x:600,y:0}, top=run(700,220,seen)
          out([top!==203&&clear(top,seen,[[700,220],[724,220]]),top>=10&&top+250<=834])""")
        self.assertEqual([True, True], got)

    def test_it_stays_where_nobody_is(self):
        got = node(self.RUN+"""
          out([run(700,110,{x:600,y:0}),run(700,520,{x:600,y:300})!==203])""")
        self.assertEqual([203, True], got)

    def test_it_does_not_hide_behind_the_buttons(self):
        got = node(self.RUN+"""
          const seen={x:600,y:0}, stick=[600,400,860,563]
          const top=run(700,220,seen,[stick]);out([top+250<=600||top,clear(top,seen,[[700,220]])])""")
        self.assertEqual([True, True], got)


class PartnerCard(unittest.TestCase):
    """The card of a new partner on a screen of 1280 x 720, showing 640 x 360 of the world."""
    def test_it_lies_beside_people_and_what_they_say(self):
        got = node("""
          globalThis.document??={documentElement:{lang:'zh',classList:{contains:()=>false}}}
          const {besidePeople:put}=await import(url+'field/card_place.js'), W=330, H=300, seen={x:100,y:50,w:640,h:360}
          const words=[380,170,470,200], people=[...L.person(420,240),...L.person(450,240)]
          const free=(at,rects,area)=>{ const x=area[0]+(area[2]-area[0]-W)/2+at[0], y=(720-H)/2+at[1]
            return x>=area[0]&&x+W<=area[2]&&y>=0&&y+H<=720&&!rects.some(([a,b,c,d])=>x<(c-100)*2&&x+W>(a-100)*2&&y<(d-50)*2&&y+H>(b-50)*2) }
          const all=[0,0,1280,720], left=[0,0,640,720], rects=[...people,words], near=[...L.person(180,240)]
          out([put(W,H,all,2,seen,[]),free(put(W,H,all,2,seen,rects),rects,all),free(put(W,H,left,2,seen,near),near,left),put(W,H,all,2,seen,[[400,200,440,240,.4]])])""")
        self.assertEqual([[0, 0], True, True, [0, 0]], got)


class Behind(unittest.TestCase):
    def test_only_painted_pixels_in_front_count(self):
        got = node("""
          // A mill 80 wide and 120 high whose lower half is as wide as the picture and the upper one a thin tower.
          const mask={cols:20,rows:30,solid:new Uint8Array(600)}
          for(let j=0;j<30;j++)for(let i=0;i<20;i++)if(j>=15||i>=8&&i<12)mask.solid[j*20+i]=1
          const mill={v:200,left:100,top:80,w:80,h:120,mask}, share=(x,y,...more)=>R.covered(x,y,[mill,...more])
          out([share(140,190).share,share(108,130).share,share(90,190).share,share(140,210).share,share(140,190,{v:203,left:120,top:190,w:40,h:20,mask:null}),share(140,190,{v:195,left:130,top:150,w:20,h:50,mask:null}).first])""")
        behind, beside_tower, beside, before, one, two = got
        self.assertGreater(behind, .9)
        self.assertEqual([0, 0, 0], [beside_tower, beside, before])
        self.assertEqual([200, 200], [one['first'], one['last']])  # what covers nobody stays out of it
        self.assertEqual(195, two)

    def test_every_building_of_every_map_can_open(self):
        places = {(z, kind, next((g['to'] for g in GATES[z] if (g['x'], g['y']) == (x, y+1)), None))
                  for z, m in enumerate(MAPS) for x, y, kind in m.get('buildings', ())}
        got = node("const places=%s\n" % json.dumps(sorted(places, key=str))+"""
          // A canvas that remembers its size and whether anything was painted.
          const paper=(w=1,h=1)=>{const g=new Proxy({canvas:null},{get:(o,k)=>k in o?o[k]:k==='measureText'?s=>({width:s.length*5}):k==='getImageData'||k==='createImageData'?(a,b,w,h)=>({data:new Uint8ClampedArray((w||a)*(h||b)*4)}):/Gradient$/.test(k)?()=>({addColorStop(){}}):()=>{},set:(o,k,v)=>(o[k]=v,true)});return g.canvas={width:w,height:h,getContext:()=>g}}
          globalThis.document={documentElement:{lang:'zh',classList:{contains:()=>false}},createElement:()=>paper()};globalThis.ImageData=class{constructor(d,w,h){Object.assign(this,{data:d,width:w,height:h})}}
          const nothing=()=>{}, tools=new Proxy({imgs:{'world-houses':paper(1254,1254),'world-landscape':paper(1254,1254)},bake:(w,h,paint)=>{const s=paper(w,h);paint(s.getContext());return s}},{get:(o,k)=>k in o?o[k]:k==='mayBake'?undefined:nothing})
          const cat=await import(url+'world/catalog.js'), {prop}=await import(url+'world/props.js'), {coverOf}=await import(url+'world/covers.js'), town=await import(url+'town_art.js')
          const school=await import(url+'school.js'), bay=await import(url+'bay.js'), sprites=await import(url+'bay_art.js'), detail=await import(url+'map_detail.js')
          const field=%s; cat.setCatalog({field,partners:[]},tools)
          const g=paper().getContext(), Q={props:new Map()}, missing=[]
          for(const [z,kind,to] of places) {
            Object.assign(Q,{z,model:null})
            // as add() of world.js paints it
            if(kind==='bay_hut') { const b={houses:['whole'],houseAt:[0]}; sprites.hut(tools.imgs['world-houses'],0,'whole'); if(!bay.hutPicture(b,0,0)) missing.push(kind); continue }
            if(kind==='school') school.building(tools,g,[],10,10,null,{x:0,y:0,w:500,h:400},0)
            else if(town.TOWN_KINDS.has(kind)) for(let n=0;n<3;n++) { town.drawBuilding(tools,g,kind,0,0,0,false,{}); await new Promise(r=>setTimeout(r)) }
            else if(!detail.house(kind)) prop(Q,kind,to??0)
            else for(let n=0;n<9 && !coverOf(Q,kind);n++) detail.things({look:{},view:{x:0,y:0,w:9,h:9},t:n+z*10,art:tools,c:g,objects:[],region:z,rest:[],people:[],row:nothing}) // a new frame may paint again
            const p=coverOf(Q,kind,to??0)
            if(!p || !p[0] || !(p[3]>20 && p[4]>20) || p.slice(1).some(n=>!Number.isFinite(n))) missing.push([z,kind])
          }
          out(missing)""" % json.dumps({k: WORLD[k] for k in ('tile', 'forms', 'looks', 'regionIds', 'zones') if k in WORLD}))
        self.assertGreater(len(places), 40)
        self.assertEqual([], got)

    def test_rings_lie_on_the_ground_round_the_thing_and_go_while_it_is_used(self):
        got = node("""
          const rings=[], g={save(){},restore(){},beginPath(){},stroke(){},fill(){},ellipse(x,y,w,h){rings.push([x,y,w,h])},setLineDash(){}}
          const {setCatalog}=await import(url+'world/catalog.js'), s=(more)=>({players:[{},{}],scene:{wild:[],people:[],play:[{id:'bell'}],...more}})
          setCatalog({field:{tile:24,forms:{}},partners:[]},{drawOn(){}})
          const pick={id:{play:'bell'},kind:'spot',at:[5,4]}, thing={x:140,y:117,half:20}, at=[[132,132],[160,132]]
          const go=(more,ground)=>{rings.length=0;O.drawFocusFor(g,s(more),0,at,0,{primary:'interact',pick},{map:{}},null,ground,thing);return rings.map(r=>r.slice(0,2))[0]||null}
          out([go({},true),go({},false),go({play:[{id:'bell',ago:1}]},true),O.inUse(s({}).scene,'bell'),O.inUse(s({play:[{id:'bell',ago:1}]}).scene,'bell'),O.inUse(s({rest:[null,[0,0,'sit',0,0,'bell']]}).scene,'bell'),O.inUse(s({play:[{id:'bell',ago:9}]}).scene,'bell')])""")
        self.assertEqual([[140, 115], None, None, False, True, True, False], got)


if __name__ == '__main__':
    unittest.main()
