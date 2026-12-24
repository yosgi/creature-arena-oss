"""The curved edges of water, sand and roads (web/shores.js) and the foam on them
(web/water_fx.js): the drawn edge stays within a few pixels of the cells one can walk or ride on,
walls stay straight, bridges join the ground, and the result does not depend on what was drawn
before. Uses only the standard library and needs node (skipped without it).
"""
import json
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from world import regions

WEB = Path(__file__).resolve().parents[1] / 'web'


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class Shores(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        zones = [dict(rows=regions.MAPS[z]['rows'], look=regions.zone_look(z), id=regions.ZONES[z]['id'])
                 for z in range(regions.OUTDOORS)]
        cls.zones = Path(cls.tmp.name) / 'zones.json'
        cls.zones.write_text(json.dumps(zones))

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def run_node(self, body):
        script = ("const T=await import(%s); const S=await import(%s); const fs=await import('node:fs');"
                  "const zones=JSON.parse(fs.readFileSync(%s,'utf8')), out=x=>console.log(JSON.stringify(x));"
                  "const wet=(z,x,y)=>'~+'.includes(z.rows[Math.max(0,Math.min(z.rows.length-1,y))][Math.max(0,Math.min(z.rows[0].length-1,x))]);%s"
                  % (json.dumps((WEB / 'terrain.js').as_uri()), json.dumps((WEB / 'shores.js').as_uri()),
                     json.dumps(str(self.zones)), body))
        out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=300)
        self.assertEqual('', out.stderr)
        return json.loads(out.stdout)

    def test_waterline_keeps_to_the_cells(self):
        # For each pixel on the wrong side of the drawn line, the distance to the nearest cell of
        # the right kind, worked out here without the tables of shores.js.
        r = self.run_node("""
          const res=[]
          for(const z of zones){
            const m=T.buildModel(z.rows,z.look), H=z.rows.length, W=z.rows[0].length
            let onLand=0, onWater=0, shore=0
            for(let j=0;j<H;j++) for(let i=0;i<W;i++){
              const own=wet(z,i,j), f=m.water(i,j)
              let edge=false
              for(let b=-1;b<=1;b++) for(let a=-1;a<=1;a++) if(wet(z,i+a,j+b)!==own) edge=true
              if(!edge) { if(own!==!!f || (f && f[0]!==99)) throw Error('plain cell '+z.id+' '+i+' '+j); continue }
              shore++
              if(z.rows[j][i]==='+') continue
              for(let k=0;k<576;k++) if((f?f[k]:-99)>=0!==own){
                const x=k%24+.5, y=(k/24|0)+.5
                let d=99
                for(let b=-1;b<=1;b++) for(let a=-1;a<=1;a++) if(wet(z,i+a,j+b)!==own)
                  d=Math.min(d,Math.hypot(a<0?x:a>0?24-x:0,b<0?y:b>0?24-y:0))
                if(own) onWater=Math.max(onWater,d); else onLand=Math.max(onLand,d)
              }
            }
            res.push([z.id,shore,onLand,onWater])
          }
          out(res)""")
        self.assertGreater(sum(shore for _, shore, _, _ in r), 1000)
        for zone, _, on_land, on_water in r:
            self.assertLessEqual(on_land, 4.01, zone)
            self.assertLessEqual(on_water, 8.01, zone)

    def test_steps_become_diagonals_and_walls_stay_straight(self):
        r = self.run_node("""
          // Water below a staircase of single cells: the line should run along the diagonal.
          const rows=Array.from({length:30},(_,y)=>Array.from({length:30},(_,x)=>x+y>=30?'~':'.').join(''))
          const off=[]
          for(const seed of [3,8,21]){
            const m=T.buildModel(rows,{},seed)
            const line=[]
            for(let x=8*24;x<22*24;x+=3) for(let y=0;y<30*24;y++){
              const f=m.water(x/24|0,y/24|0)
              if(f && f[y%24*24+x%24]>=0) { line.push((x+y)/Math.SQRT2); break }
            }
            const mean=line.reduce((a,b)=>a+b)/line.length
            off.push(Math.max(...line.map(v=>Math.abs(v-mean))))
          }
          // The walls of canals: the same column of pixels all the way down.
          const walls=[]
          for(const z of zones) for(const [x0,y0,x1,y1] of z.look.straight||[]){
            const m=T.buildModel(z.rows,z.look), left=new Set(), right=new Set()
            for(let y=y0+1;y<y1;y++) if([y-1,y,y+1].every(v=>wet(z,x0,v)) && z.rows[y][x0]==='~' && z.rows[y][x0-1]!=='~' && z.rows[y][x1+1]!=='~') for(let k=0;k<24;k++){
              left.add(m.water(x0,y).subarray(k*24,k*24+24).findIndex(v=>v>=0))
              right.add(m.water(x1,y).subarray(k*24,k*24+24).findLastIndex(v=>v>=0))
            }
            walls.push([z.id,[...left],[...right]])
          }
          out({off,walls})""")
        for off in r['off']:
            # The corners of the cells lie 8.5 px off that diagonal.
            self.assertLess(off, 4.5)
        self.assertEqual(['tide_town', 'maple_bridge', 'fog_harbor', 'fog_harbor'], [w[0] for w in r['walls']])
        # A quay runs from west to east: test_a_quay_is_straight.
        for zone, left, right in r['walls'][1:]:
            self.assertEqual((1, 1), (len(left), len(right)), zone)

    def test_a_quay_is_straight(self):
        # Tide Town: the same row of pixels all along the foot of the quay and beside the gym.
        r = self.run_node("""
          const z=zones.find(z=>z.id==='tide_town'), m=T.buildModel(z.rows,z.look), foot=new Set(), side=new Set()
          let cells=0
          for(let x=37;x<=39;x++) if(z.rows[35][x]!=='~' && z.rows[36][x]==='~') { cells++; for(let p=0;p<24;p++) { let k=0; while(m.water(x,36)[k*24+p]<0) k++; foot.add(k) } }
          for(let y=35;y<=36;y++) if(z.rows[y][50]!=='+' || z.rows[y][51]==='~') { cells++; for(let p=0;p<24;p++) side.add(m.water(51,y).subarray(p*24,p*24+24).findIndex(v=>v>=0)) }
          out({cells,foot:[...foot],side:[...side]})""")
        self.assertEqual(5, r['cells'])
        self.assertEqual((1, 1), (len(r['foot']), len(r['side'])), r)

    def test_bridges_join_the_ground(self):
        # On land in front of a bridge there is neither water nor bank in the middle of the way.
        r = self.run_node("""
          const bad=[]
          let seen=0
          for(const z of zones){
            const m=T.buildModel(z.rows,z.look)
            z.rows.forEach((row,j)=>[...row].forEach((k,i)=>{
              if(!'.=,'.includes(k)) return
              for(const [a,b] of [[1,0],[-1,0],[0,1],[0,-1]]){
                if(z.rows[j+b]?.[i+a]!=='+') continue
                seen++
                const f=m.water(i,j)
                // The row of pixels touching the bridge, all of it.
                for(let n=0;n<24;n++){
                  const x=a>0?23:a<0?0:n, y=b>0?23:b<0?0:n
                  if(f && f[y*24+x]>=0) bad.push([z.id,i,j,n])
                }
              }
            }))
          }
          out({bad:bad.slice(0,9),seen})""")
        self.assertGreater(r['seen'], 50)
        self.assertEqual([], r['bad'])

    def test_fields_join_and_do_not_depend_on_order(self):
        r = self.run_node("""
          const res=[]
          for(const id of ['tide_town','starfall_lake','maple_bridge']){
            const z=zones.find(z=>z.id===id), a=T.buildModel(z.rows,z.look), b=T.buildModel(z.rows,z.look)
            const H=z.rows.length, W=z.rows[0].length
            let same=true, jump=0
            for(const l of [1,2,4,6,7]){
              const first=[]
              for(let j=0;j<H;j++) for(let i=0;i<W;i++) first.push(a.fields[l](i,j)?.join())
              for(let j=H;j--;) for(let i=W;i--;) if(b.fields[l](i,j)?.join()!==first[j*W+i]) same=false
              if(l===2) continue
              const deck=(i,j)=>l===6 && z.rows[j][i]==='+' // planks cover what lies under a bridge
              for(let j=0;j<H;j++) for(let i=0;i<W-1;i++){
                const p=a.fields[l](i,j), q=a.fields[l](i+1,j)
                if(p && q && p[0]!==99 && q[0]!==99 && !deck(i,j) && !deck(i+1,j)) for(let y=0;y<24;y++) if(Math.abs(p[y*24+23])<8) jump=Math.max(jump,Math.abs(p[y*24+23]-q[y*24]))
              }
            }
            res.push([id,same,jump])
          }
          out(res)""")
        for zone, same, jump in r:
            self.assertTrue(same, zone)
            # One pixel further is at most about one more pixel from the edge.
            self.assertLess(jump, 2, zone)

    def test_depth_follows_the_coast(self):
        r = self.run_node("""
          // An islet of 3x3 cells in open sea: how far the shallow water reaches in 16 directions.
          const rows=Array.from({length:31},(_,y)=>Array.from({length:31},(_,x)=>Math.abs(x-15)<2&&Math.abs(y-15)<2?'.':'~').join(''))
          const res=[]
          for(let seed=1;seed<9;seed++){
            const m=T.buildModel(rows,{coast:true},seed), far=[]
            for(let n=0;n<16;n++) for(let r=24;r<300;r++){
              const x=372+Math.cos(n*Math.PI/8)*r|0, y=372+Math.sin(n*Math.PI/8)*r|0, f=m.fields[7](x/24|0,y/24|0)
              if(f && f[y%24*24+x%24]>=0) { far.push(r); break }
            }
            res.push(far)
          }
          // Rivers up to four cells wide have no deep middle.
          const river=Array.from({length:20},()=>'.....~~~~.....'), deep=T.buildModel(river,{},5).member[7].some(v=>v)
          out({res,deep})""")
        self.assertFalse(r['deep'])
        straight = [f[n] for f in r['res'] for n in (0, 4, 8, 12)]
        diagonal = [f[n] for f in r['res'] for n in (2, 6, 10, 14)]
        # A square would reach 1.41 times as far in the diagonals.
        self.assertLess(sum(diagonal) / sum(straight), 1.15)
        self.assertGreater(min(straight), 60)

    def test_foam_lies_on_the_waterline(self):
        r = self.run_node("""
          const res=[]
          for(const id of ['tide_town','shipwreck_bay','red_rock_valley','orchard_slope']){
            const z=zones.find(z=>z.id===id), m=T.buildModel(z.rows,z.look)
            const {cells,at}=T.foamCells(m), big=T.foamAtlas(m), size=T.foamSize(m)
            let stray=0, painted=0, differ=0
            cells.forEach(([x,y],n)=>{
              const t=T.foamTile(m,n), f=m.water(x,y)
              if(at[y*m.W+x]!==n) differ++
              for(let q=0;q<t.h;q++) for(let p=0;p<24;p++){
                const a=t.data[(q*24+p)*4+3]
                if(a!==big.data[((t.y+q)*big.w+t.x+p)*4+3]) differ++
                if(!a) continue
                painted++
                const v=f[q%24*24+p]
                if(v<0 || v>5) stray++
              }
            })
            res.push({id,cells:cells.length,painted:painted>0,stray,differ,fits:size.w<=1024&&size.h<=4096&&big.w===size.w&&big.h===size.h})
          }
          out(res)""")
        for z in r:
            self.assertEqual((0, 0, True), (z['stray'], z['differ'], z['fits']), z['id'])
            self.assertEqual(z['id'] != 'orchard_slope', z['painted'], z['id'])


if __name__ == '__main__':
    unittest.main()
