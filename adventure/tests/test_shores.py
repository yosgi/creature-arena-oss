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

    def test_whoever_stands_at_the_water_has_dry_shoes(self):
        # Every place in every cell of land beside water, on every map: where web/world/dry_feet.js draws
        # somebody who stands there. Under the shoes is no pixel of water (a toe may touch the line).
        r = self.run_node("""
          const D=await import(%s), res=[]
          for(const z of zones){
            const m=T.buildModel(z.rows,z.look), at=(x,y)=>{ const f=m.water(Math.floor(x/24),Math.floor(y/24)); return f?f[Math.floor(y)%%24*24+Math.floor(x)%%24]:-99 }
            let seen=0, before=0, wet=0, toes=0, off=0, far=0, jump=0, middle=0
            z.rows.forEach((row,j)=>[...row].forEach((k,i)=>{
              const near=[-1,0,1].flatMap(b=>[-1,0,1].map(a=>z.rows[j+b]?.[i+a])).join('')
              if('~+'.includes(k)) { const [u,v]=D.dryFeet(m,i*24+3,j*24+3); if(u!==i*24+3 || v!==j*24+3) off++ }  // swimmers, boats, bridges
              if(!'.,='.includes(k) || !near.includes('~')) return
              const [c,d]=D.dryFeet(m,i*24+12,j*24+12)
              middle=Math.max(middle,Math.hypot(c-i*24-12,d-j*24-12))
              for(let y=.5;y<24;y+=2) for(let x=.5;x<24;x+=2){
                const X=i*24+x, Y=j*24+y, [u,v]=D.dryFeet(m,X,Y)
                far=Math.max(far,Math.hypot(u-X,v-Y))
                if(!'.,=+'.includes(z.rows[Math.floor(v/24)]?.[Math.floor(u/24)])) off++
                if(x<23) { const [p,q]=D.dryFeet(m,X+1,Y); jump=Math.max(jump,Math.hypot(p-u,q-v)) }
                if(near.includes('+')) continue  // before the planks it fades out
                seen++
                if(at(X,Y)>=0) before++
                if(at(u,v)>=0) wet++
                if([[-5,0],[5,0],[-4,-3],[4,-3],[0,1]].some(([a,b])=>at(u+a,v+b)>=1)) toes++
              }
            }))
            res.push({id:z.id,seen,before,wet,toes,off,far,jump,middle})
          }
          out(res)""" % json.dumps((WEB / 'world/dry_feet.js').as_uri()))
        self.assertGreater(sum(z['before'] for z in r), 1000)  # the curve does cut the corners
        for z in r:
            self.assertEqual((0, 0, 0), (z['wet'], z['toes'], z['off']), z)
            self.assertLess(z['far'], 16, z)
            self.assertLess(z['jump'], 5, z)  # nobody hops while walking along the bank
            self.assertEqual(0, z['middle'], z)

    def test_nobody_hops_sideways_on_the_way_along_the_bank(self):
        # The server moves in steps and the picture glides after it. A real place on the line between two
        # cells is reached from the water side by the gliding one, which must not count.
        r = self.run_node("""
          globalThis.document={documentElement:{lang:'zh',hasAttribute:()=>false,classList:{contains:()=>false}},createElement:()=>({getContext:()=>({putImageData(){}})})}
          globalThis.ImageData=class{};globalThis.localStorage={getItem:()=>null};globalThis.location={search:''}
          const M=await import(%s), D=await import(%s), z=zones.find(q=>q.id==='windmill_meadow'), m=T.buildModel(z.rows,z.look)
          const blend=1-Math.exp(-19/60), ways=[]
          // Straight and slanted ways through every cell of land at the water, and out of the water ashore.
          z.rows.forEach((row,j)=>[...row].forEach((k,i)=>{
            const near=[-1,0,1].flatMap(b=>[-1,0,1].map(a=>z.rows[j+b]?.[i+a])).join('')
            if('.,='.includes(k) && near.includes('~')) for(const [dx,dy] of [[1,0],[-1,0],[0,1],[0,-1],[1,1],[-1,1],[1,-1],[-1,-1]])
              ways.push([i*24+(dx<0?0:dx>0?23.99:0),j*24+12,dx,dy])
          }))
          let hop=0, least=1, wrong=0, seen=0
          for(const key of ['p0',7]) for(const [ex,ey,dx,dy] of ways) {
            M.dropFrame(key)
            let last=null, base=null, from=null
            for(let n=0;n<100;n++) {
              const s=Math.min(6,Math.floor(n/4.5)), x=ex-dx*(6-s)*8, y=ey-dy*(6-s)*8
              const p=M.ashore(key,m,x,y,blend,1/60), b=M.frames.get(key)
              if(last) hop=Math.max(hop,Math.hypot(p[0]-last[0]-b[0]+base[0],p[1]-last[1]-b[1]+base[1]))
              last=p; base=[...b]
            }
            const [u,v]=D.dryFeet(m,ex,ey)
            if(Math.hypot(u-last[0],v-last[1])>.1) wrong++
            if(Math.hypot(u-ex,v-ey)>3) seen++
          }
          out([ways.length,hop,wrong,seen])""" % (json.dumps((WEB / 'world/motion.js').as_uri()), json.dumps((WEB / 'world/dry_feet.js').as_uri())))
        ways, hop, wrong, seen = r
        self.assertGreater(ways, 1000)
        self.assertGreater(seen, 100)
        self.assertLess(hop, 1.01)  # pixels in one frame on top of the walk itself, which makes 2
        self.assertEqual(0, wrong)  # and at rest they are where dry_feet.js says

    def test_a_tap_finds_a_wild_creature_where_it_is_drawn(self):
        r = self.run_node("""
          globalThis.document={documentElement:{lang:'zh',hasAttribute:()=>false,classList:{contains:()=>false}},createElement:()=>({getContext:()=>({putImageData(){}})})}
          globalThis.ImageData=class{};globalThis.localStorage={getItem:()=>null};globalThis.location={search:''}
          const M=await import(%s), list=[[1,'a',100,100],[2,'b',130,100]]
          M.wildAt.set(1,[114,100])
          out([M.wildUnder(list,118,91,17,9)[0],M.wildUnder(list,92,91,17,9)??null,M.wildUnder(list,128,91,17,9)[0]])"""
                          % json.dumps((WEB / 'world/motion.js').as_uri()))
        self.assertEqual([1, None, 2], r)
        self.assertEqual(2, (WEB / 'field.js').read_text(encoding='utf-8').count('wildUnder(state.scene.wild'))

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
            if(y1-y0<2) continue  // too short to measure here: the sluice, test_map_windmill_meadow.py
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
    def test_single_cells_and_ends_of_strips_stay_whole(self):
        r = self.run_node("""
          const share=(f,min=0)=>f?f.reduce((n,v)=>n+(v>=min),0)/576:0
          const pools=[], ends=[]
          for(const z of zones){
            const m=T.buildModel(z.rows,z.look), H=z.rows.length, W=z.rows[0].length
            for(const [kinds,l,list] of [['~+',6,pools],['=+',4,ends]]) z.rows.forEach((row,j)=>[...row].forEach((k,i)=>{
              if(k!==kinds[0] || !i || !j || i===W-1 || j===H-1) return
              const near=[[0,-1],[1,0],[0,1],[-1,0]].filter(([a,b])=>kinds.includes(z.rows[j+b][i+a])).length
              if(near<(l===6?1:2)) list.push([z.id,i,j,share(m.fields[l](i,j))])
            }))
          }
          out({pools,ends})""")
        self.assertIn(['rocky_shore', 4, 34], [p[:3] for p in r['pools']])
        self.assertTrue({('north_wind', 41, 7), ('shipwreck_bay', 59, 35), ('elder_heart', 32, 16)}
                        <= {tuple(e[:3]) for e in r['ends']})
        for zone, x, y, share in r['pools'] + r['ends']:
            self.assertGreater(share, .5, (zone, x, y))

    def test_walls_named_in_the_looks_are_real(self):
        # Each is a list of cells [x0, y0, x1, y1] inside the map, corners in order, with water in it.
        for z in range(regions.OUTDOORS):
            look, rows = regions.zone_look(z), regions.MAPS[z]['rows']
            zone = regions.ZONES[z]['id']
            self.assertIsInstance(look.get('straight', []), (list, tuple), zone)
            for r in look.get('straight', []):
                self.assertIsInstance(r, (list, tuple), zone)
                self.assertEqual([int] * 4, [type(v) for v in r], (zone, r))
                x0, y0, x1, y1 = r
                self.assertTrue(0 <= x0 <= x1 < len(rows[0]) and 0 <= y0 <= y1 < len(rows), (zone, r))
                self.assertTrue(any(c in '~+' for row in rows[y0:y1 + 1] for c in row[x0:x1 + 1]), (zone, r))

    def test_a_slip_in_the_walls_does_not_stop_a_map(self):
        r = self.run_node("""
          const z=zones.find(z=>z.id==='fog_harbor'), good=z.look.straight
          const draw=straight=>Buffer.from(T.renderChunk(T.buildModel(z.rows,{...z.look,straight}),16,30,6,6).data).toString('base64')
          const none=draw(undefined), real=draw(good)
          const bad=['18,6,19,36',{x:1},7,null,[null],['ab'],[[19,36,18,6]],[[18,6,19]],[[18,NaN,19,36]],[['18',6,19,36]]].map(b=>draw(b)===none)
          out({bad,differ:real!==none,rest:draw([...good,[19,36,18,6],'x'])===real})""")
        self.assertTrue(r['differ'])
        self.assertEqual([True] * 10, r['bad'])
        self.assertTrue(r['rest'], 'the good walls stay when another one is wrong')

    def test_stone_rim_ends_with_its_wall(self):
        r = self.run_node("""
          const res=[]
          for(const z of zones) for(const r of z.look.straight||[]) {
            // Every pixel near the ends of the wall that would be stone, and how far past the wall it lies.
            let past=0, stone=0
            for(let y=(r[1]-1)*24;y<(r[3]+2)*24;y++) for(let x=(r[0]-1)*24;x<(r[2]+2)*24;x++) if(S.stoneAt([r],x,y)) {
              stone++
              past=Math.max(past,Math.min(Math.max(r[0]*24-x,x-(r[2]+1)*24+1,0),Math.max(r[1]*24-y,y-(r[3]+1)*24+1,0)))
            }
            res.push([z.id,stone>0,past])
          }
          // The sand beside the mouth of the canal, one cell below its end: beach, no paving stones.
          const z=zones.find(z=>z.id==='fog_harbor'), m=T.buildModel(z.rows,z.look), [x0,,,y1]=z.look.straight[0]
          const img=T.renderChunk(m,x0-1,y1+1,1,1), stones=new Set(m.pal.ramps.cobble.map(c=>[...c].slice(0,3).join()))
          let grey=0
          for(let k=0;k<img.data.length;k+=4) if(stones.has([img.data[k],img.data[k+1],img.data[k+2]].join())) grey++
          out({res,grey})""")
        for zone, stone, past in r['res']:
            self.assertEqual((True, 0), (stone, past), zone)
        self.assertEqual(0, r['grey'])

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
