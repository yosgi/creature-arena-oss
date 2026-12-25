"""Hands and poses that every map shares: web/gestures.js, painted by trainer_art.js as part of the person."""
import json
import subprocess
import unittest
from pathlib import Path

WEB = Path(__file__).parents[1]/'web'
SETUP = """
const url=%s, G=await import(url+'gestures.js'), T=await import(url+'trainer_art.js'), out=v=>console.log(JSON.stringify(v))
const dots=(spec,way,hands,low)=>{ const d={}, g={fillRect(x,y){ d[(x-T.CELL/2)+','+y]=this.fillStyle }}; T.paintReach(g,{...spec,hat:null},way,hands,null,low); return d }
const looks=[...T.PEOPLE.slice(0,8).map((_,i)=>[i,T.lookOf(i)]),...Object.keys(T.OUTFIT_LOOKS).map((k,i)=>[k,T.lookOf(i%%8,T.OUTFIT_LOOKS[k])])]
"""


def node(body):
    done = subprocess.run(['node', '--input-type=module', '-e', SETUP % json.dumps(WEB.as_uri()+'/')+body],
                          capture_output=True, text=True, timeout=60)
    if done.returncode:
        raise AssertionError(done.stderr[-1500:])
    return json.loads(done.stdout)


class Gestures(unittest.TestCase):
    def test_hands_are_within_an_arm_and_beside_the_face(self):
        bad = node("""
          const bad=[], check=(name,face,g)=>g.hands.forEach(h=>{ if(!h)return
            const [x,y]=h, whole=h.every(Number.isInteger), low=g.low?T.LOW[g.low].down:0
            if(!whole||Math.abs(x)>13||y<-18||y>0||y<-10.5+low&&Math.abs(x)<(g.low?5:8)&&![1,4].includes(face)) bad.push([name,face,h]) })
          for(let t=0;t<7;t+=.13)for(const face of [0,2,4,6]) {
            for(const [dx,dy] of [[30,-40],[-3,-15],[4,9],[-12,-20]])for(const both of [false,true]) check('reach',face,G.reach(face,dx,dy,both))
            check('crank',face,G.crank(face,face===2?-10:10,-8,t*7)); check('push',face,G.push(face,t%1)); check('wave',face,G.wave(face,t)); check('brim',face,G.brim(face)); check('cheer',face,G.cheer(face,t))
            check('feed',face,G.feed(face,t%1)); check('write',face,G.write(face,t)); check('carry',face,G.carry(face)); check('haul',0,G.haul(t))
          }
          for(const to of [-1,1]) check('show',0,G.show(to,1))
          out(bad.slice(0,6))""")
        self.assertEqual([], bad)

    def test_a_raised_arm_is_short_and_slants_from_the_shoulder_past_the_face(self):
        """No water pipe: neither a level stretch at the waist nor an upright one, and the face stays free."""
        bad = node("""
          const bad=[], sleeves=['#010101','#020202','#030303']
          for(const i of [0,1,3,5])for(const [f,way] of [[0,3],[4,1],[2,2],[6,0]])for(const [name,g] of [['wave',G.wave(f,.17)],['wave',G.wave(f,.52)],['brim',G.brim(f)],['cheer',G.cheer(f,.2)]]) {
            const s={...T.lookOf(i),top:sleeves}, side=f%4, d=dots(s,way,g.hands), still=dots(s,way,null)
            const h=g.hands.find((q,n)=>q&&(side||n===1)), dir=Math.sign(h[0]), sy=22-31, sx=dir*4
            const long=Math.hypot(h[0]-sx,h[1]-sy); if(long>11.5) bad.push([i,f,name,'long',long])
            const out=Object.entries(d).filter(([k,c])=>sleeves.includes(c)).map(([k])=>k.split(',').map(Number)).filter(([x])=>dir>0?x>=5:x<=-6)
            const wide=y=>out.filter(q=>q[1]===y).length, high=x=>out.filter(q=>q[0]===x).length
            for(const [,y] of out) if(wide(y)>5) bad.push([i,f,name,'level',y,wide(y)])
            for(const [x] of out) if(high(x)>9) bad.push([i,f,name,'upright',x,high(x)])
            if(side) for(const [k,c] of Object.entries(still)) { const [x,y]=k.split(',').map(Number); if(y>=14&&y<=19&&c===s.skin&&Math.abs(x)<6&&d[k]!==c) bad.push([i,f,name,'face',k]) }
          }
          out(bad.slice(0,8))""")
        self.assertEqual([], bad)

    def test_whoever_is_low_keeps_body_shoulders_hands_and_legs(self):
        """Every hero and every outfit, from all sides: no head on two trouser legs."""
        bad = node("""
          const bad=[]
          for(const [name,s] of looks)for(const low of Object.keys(T.LOW))for(const way of [0,1,2,3]) {
            const d=dots(s,way,null,low), at=(x0,x1,y0,y1)=>Object.entries(d).filter(([k])=>{ const [x,y]=k.split(',').map(Number); return x>=x0&&x<=x1&&y>=y0&&y<=y1 }), rows=new Set(at(-9,8,23,31).map(([k])=>+k.split(',')[1]))
            const body=at(-6,5,24,29).length, stand=dots(s,way,null,null), tall=o=>Math.min(...Object.keys(o).map(k=>+k.split(',')[1]))
            if(rows.size<9||body<54) bad.push([name,low,way,rows.size,body])
            if(tall(d)-tall(stand)!==T.LOW[low].down+(T.LOW[low].bow||0) && name<8) bad.push([name,low,way,tall(stand),tall(d)])
          }
          for(const [name,s] of looks.slice(0,8))for(const low of Object.keys(T.LOW)) {
            const colours=Object.values(dots(s,3,null,low)), n=c=>colours.filter(q=>c.includes(q)).length
            if(n(s.top)<5||n(s.bottom)<2||n([s.skin])<25) bad.push([name,low,n(s.top),n(s.bottom),n([s.skin])])
          }
          out(bad.slice(0,8))""")
        self.assertEqual([], bad)

    def test_left_is_the_mirror_of_right_and_hands_are_where_they_should_be(self):
        same, hands = node("""
          const s=T.lookOf(0), right=dots(s,0,[[10,-6],null],'crouch'), left=dots(s,2,[[-10,-6],null],'crouch')
          const mirror=Object.fromEntries(Object.entries(left).map(([k,c])=>{ const [x,y]=k.split(',').map(Number); return [(-1-x)+','+y,c] }))
          const w=G.write(0,0), page=dots(s,3,w.hands,w.low)
          out([JSON.stringify(Object.entries(right).sort())===JSON.stringify(Object.entries(mirror).sort()),
            [right['9,25'], ...w.hands.map(([x,y])=>page[(x-1)+','+(31+y)])].map(c=>c===s.skin)])""")
        self.assertTrue(same)
        self.assertEqual([True]*3, hands)


if __name__ == '__main__':
    unittest.main()
