"""Hints, bubbles and the text box never cover a face, the thing in use or each other
(web/world/labels.js, web/field/toast_place.js); the camera leaves the buttons of the page
(web/world/free_room.js); who is behind a house shows through it (web/world/reveal.js)."""
import json
import subprocess
import unittest
from pathlib import Path

WEB = Path(__file__).parents[1]/'web'
SETUP = """
const url=%s, L=await import(url+'world/labels.js'), B=await import(url+'world/bond.js'), F=await import(url+'world/free_room.js')
const R=await import(url+'world/reveal.js'), T=await import(url+'field/toast_place.js'), O=await import(url+'world/overlays.js')
const drawn=[]
const c={font:'',measureText:s=>({width:[...s].reduce((n,x)=>n+(x>'\\u2fff'?10:5),0)}),save(){},restore(){},beginPath(){},fill(){},moveTo(){},lineTo(){},translate(){},scale(){},roundRect(x,y,w,h){drawn.push([x,y,x+w,y+h])},fillText(s){drawn.push(s)}}
const hit=(a,b)=>a[0]<b[2]&&a[2]>b[0]&&a[1]<b[3]&&a[3]>b[1]
const out=v=>console.log(JSON.stringify(v))
"""


def node(body):
    script = SETUP % json.dumps(WEB.as_uri()+'/')+body
    out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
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
