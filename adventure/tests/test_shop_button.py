"""Walking up to a counter with somebody behind it, from any side, ends with the button of the shop
(web/field/nearby.js). An empty shop has a counter to look at, and what lies at its end stays in reach."""
import json
import subprocess
import unittest
from pathlib import Path

from activities.life import GOODS, KEEPERS, PEOPLE
from world.furniture import FURNITURE
from world.regions import MAPS, OUTDOORS, REGION_IDS
from world.rooms import ROOMS

WEB = Path(__file__).resolve().parents[1]/'web'
SHOPS = [rid for rid, room in ROOMS.items() if 'counter' in room and rid in REGION_IDS]
CODE = """
const [url,shops]=[%s,JSON.parse(process.argv[1])]
const W=await import(url+'world.js'), C=await import(url+'field/context.js'), n=await import(url+'field/nearby.js')
W.initWorld({field:{tile:24,forms:{},zones:[],rooms:[],looks:[],items:{}},partners:[]},{})
const out={}
let z=0
for(const [name,{map,who,owner,item}] of Object.entries(shops)) for(const served of ['owner','keeper','nobody']) for(const seat of [0,1]) {
  const [a,b]=map.room.counter, [i,j]=map.room.keeper, open=(x,y)=>map.rows[y]?.[x]==='.', region=z++
  if(served==='keeper' && !who) continue
  W.enterRegion(region,{...map,item})
  const people=served==='owner'?[[owner,'x',8,i,j,true,0,false]]:[], keeper=served==='keeper'?[who,8,{},i,j,'']:null
  const at=(x,y,face)=>{
    const pos=[x*24+12,y*24+12], me={face,pos,region}, other={face:0,pos:[-900,-900],region}
    C.setState({players:seat?[other,me]:[me,other],scene:{counter:true,lines:[null,null],people,keeper,signs:[],routes:[],glints:[],trip:null}},seat)
    n.promptNear(...pos)
    return n.interactPick?.id
  }
  // Every half step of the way, starting as far off as the room allows; then they turn to the counter.
  const walk=(dx,dy,face)=>{
    let far=0
    while(far<5 && open(a+dx*(far+1),b+dy*(far+1))) far++
    at(-20,-20,0)
    for(let k=far;k>=0;k-=.25) at(a+dx*k,b+dy*k,face)
    return [far,at(a,b,face),at(a,b,4)]
  }
  const [u,v]=map.inspect
  out[name+' '+served+' '+seat]={below:walk(0,1,4),left:walk(-1,0,6),right:walk(1,0,2),end:(at(-20,-20,0),at(u,v+1,4))}
}
console.log(JSON.stringify(out))
"""


class ShopButton(unittest.TestCase):
    def test_every_way_to_the_counter_ends_in_the_shop(self):
        self.assertEqual(5, len(SHOPS))
        shops, counters = {}, {}
        for rid in SHOPS:
            z = REGION_IDS.index(rid)
            data, n = MAPS[z], z-OUTDOORS
            shops[rid] = dict(map=dict(rows=data['rows'], inspect=data['inspect'], gates=[], room=data['room'],
                                       furniture=[[f[0], *f[1:5], f[0]] for f in FURNITURE[n]]),
                              item='x', owner=n, who=KEEPERS[n][0] if n in KEEPERS else None)
            x, y = data['room']['counter']
            counters[rid] = next(k for k, f in enumerate(FURNITURE[n]) if f[1] <= x < f[1]+f[3] and f[2] == y-1)
            self.assertIn(n, GOODS)
        done = subprocess.run(['node', '--input-type=module', '-e', CODE % json.dumps(WEB.as_uri()+'/'),
                               json.dumps(shops)], capture_output=True, text=True, timeout=60)
        self.assertEqual(0, done.returncode, done.stderr[-1500:])
        got = json.loads(done.stdout)
        self.assertGreaterEqual(len(got), 20)
        for case, ways in got.items():
            rid, served, _ = case.split()
            want = {'owner': {'talk': shops[rid]['owner']}, 'keeper': 'counter', 'nobody': {'prop': counters[rid]}}[served]
            for way in ('below', 'left', 'right'):
                with self.subTest(case=case, way=way):
                    self.assertEqual(want, ways[way][2], ways[way])
                    if way == 'below':
                        self.assertEqual(want, ways[way][1])
            with self.subTest(case=case, at='the end of the counter'):
                self.assertEqual('inspect', ways['end'])


if __name__ == '__main__':
    unittest.main()
