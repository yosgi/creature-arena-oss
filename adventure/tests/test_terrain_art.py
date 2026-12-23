"""The pixel art of the terrain (web/palette.js, web/terrain.js, web/flora.js): always the same
result, the masks of the 47 autotile shapes, colour steps, and every zone can be drawn. Only
uses the standard library and needs node (skipped without it). Maps and looks come straight
from world/regions.py and reach node through a temporary file.
"""
import json
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from world import regions

WEB = Path(__file__).resolve().parents[1] / 'web'


def reference_blob():
    """An independent reference: a corner bit only counts when both neighbouring sides are set.
    Returns (47 masks, 256 -> index).
    """
    def reduce(m):
        r = m & (1 | 4 | 16 | 64)
        for corner, a, b in ((2, 1, 4), (8, 4, 16), (32, 16, 64), (128, 64, 1)):
            if m & corner and m & a and m & b:
                r |= corner
        return r
    masks = sorted({reduce(m) for m in range(256)})
    return masks, [masks.index(reduce(m)) for m in range(256)]


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class TerrainArt(unittest.TestCase):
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

    def run_node(self, body, timeout=120):
        script = ("const T=await import(%s); const P=await import(%s); const F=await import(%s);"
                  "const fs=await import('node:fs'); const zones=JSON.parse(fs.readFileSync(%s,'utf8'));"
                  "const out=x=>console.log(JSON.stringify(x));"
                  "const digest=a=>{let h=2166136261;for(let i=0;i<a.length;i++){h^=a[i];h=Math.imul(h,16777619)>>>0}return h};%s"
                  % (json.dumps((WEB / 'terrain.js').as_uri()), json.dumps((WEB / 'palette.js').as_uri()),
                     json.dumps((WEB / 'flora.js').as_uri()), json.dumps(str(self.zones)), body))
        out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=timeout)
        self.assertEqual('', out.stderr)
        return json.loads(out.stdout)

    def test_blob_mapping_all_256_masks(self):
        r = self.run_node("out({masks:T.BLOB_MASKS, index:[...T.BLOB_INDEX], full:T.FULL,"
                          "viaFn:Array.from({length:256},(_,m)=>T.blobIndex(m)),"
                          "viaNeighbours:Array.from({length:256},(_,m)=>T.blobIndex(T.neighbourMask((dx,dy)=>{"
                          "const k=[[0,-1],[1,-1],[1,0],[1,1],[0,1],[-1,1],[-1,0],[-1,-1]].findIndex(([a,b])=>a===dx&&b===dy);"
                          "return (m>>k)&1})))})")
        masks, index = reference_blob()
        self.assertEqual(47, len(masks))
        self.assertEqual(masks, r['masks'])
        self.assertEqual(index, r['index'])
        self.assertEqual(index, r['viaFn'])
        # The bit order of neighbourMask (N NE E SE S SW W NW) matches the mask.
        self.assertEqual(index, r['viaNeighbours'])
        self.assertEqual(index[255], r['full'])
        self.assertEqual(0, index[0])
        # A single corner without both of its sides does not change the shape.
        for m in range(256):
            for corner, a, b in ((2, 1, 4), (8, 4, 16), (32, 16, 64), (128, 64, 1)):
                if not (m & a and m & b):
                    self.assertEqual(index[m], index[m | corner])

    def test_blob_shapes_are_seamless(self):
        r = self.run_node("""
          const sign=s=>Array.from(s,v=>v>=0?1:0)
          const res={}
          for(const [margin,amp,seed] of [[6,2,9],[2.5,1.6,4],[1,1.2,77]]){
            const full=sign(T.blobShape(T.FULL,margin,amp,seed)), lone=sign(T.blobShape(0,margin,amp,seed))
            // Vertical corridors (N and S connected, E and W not) fit when stacked, horizontal ones side by side.
            const v=sign(T.blobShape(T.blobIndex(1|16),margin,amp,seed)), h=sign(T.blobShape(T.blobIndex(4|64),margin,amp,seed))
            res[seed]={full:full.every(x=>x), loneEdges:[0,23].every(i=>lone.slice(i*24,i*24+24).every(x=>!x)) && lone.filter((_,k)=>k%24===0||k%24===23).every(x=>!x),
              loneCenter:lone[12*24+12], vertical:v.slice(0,24).join()===v.slice(23*24).join(), horizontal:h.filter((_,k)=>k%24===0).join()===h.filter((_,k)=>k%24===23).join(),
              vSides:v.filter((_,k)=>k%24===0).every(x=>!x)}
          }
          out(res)""")
        for seed, s in r.items():
            self.assertTrue(s['full'], seed)
            self.assertTrue(s['loneEdges'], seed)
            self.assertEqual(1, s['loneCenter'], seed)
            self.assertTrue(s['vertical'], seed)
            self.assertTrue(s['horizontal'], seed)
            self.assertTrue(s['vSides'], seed)

    def test_generation_is_deterministic(self):
        r = self.run_node("""
          const res={tiles:{},chunks:{},sprites:{}}
          for(const mat of T.MATERIALS){
            const a=T.baseTile(mat,2,9), b=T.baseTile(mat,2,9), c=T.baseTile(mat,2,10)
            res.tiles[mat]=[digest(a)===digest(b), digest(a)!==digest(c), a.every(v=>v<6 || (v>=16 && v<16+P.ACCENTS.length))]
          }
          for(const z of [9,3,7,24]){
            const zone=zones[z], m1=T.buildModel(zone.rows,zone.look), m2=T.buildModel(zone.rows,zone.look)
            const a=T.renderChunk(m1,2,3), b=T.renderChunk(m2,2,3)
            res.chunks[z]=[digest(a.data)===digest(b.data), digest(a.data), digest(T.foamAtlas(m1).data)===digest(T.foamAtlas(m2).data),
              digest(T.shimmerAtlas(m1).data)===digest(T.shimmerAtlas(m2).data)]
          }
          const pal=P.zonePalette(zones[9].look)
          res.sprites=[digest(F.treeSprite(pal,{seed:9,n:1}).data)===digest(F.treeSprite(pal,{seed:9,n:1}).data),
            digest(F.treeSprite(pal,{seed:9,n:1}).data)!==digest(F.treeSprite(pal,{seed:9,n:2}).data),
            digest(F.rockSprite(pal,{seed:9,n:0}).data)===digest(F.rockSprite(pal,{seed:9,n:0}).data),
            digest(F.pineSprite(pal,{seed:9,n:3,frost:true}).data)===digest(F.pineSprite(pal,{seed:9,n:3,frost:true}).data)]
          out(res)""")
        for mat, (same, differs, codes) in r['tiles'].items():
            self.assertTrue(same, mat)
            self.assertTrue(differs, mat)
            self.assertTrue(codes, mat)
        for z, (same, _, foam, shimmer) in r['chunks'].items():
            self.assertTrue(same and foam and shimmer, z)
        self.assertEqual([True] * 4, r['sprites'])

    def test_palette_ramps(self):
        r = self.run_node("""
          const res={zones:[],hex:P.toHex(P.parseHex('#9cc76e')),hue:null}
          for(const zone of zones){
            const pal=P.zonePalette(zone.look), bad=[]
            for(const [k,ramp] of Object.entries(pal.ramps)){
              if(ramp.length!==P.STEPS) bad.push(k+':len')
              for(let i=1;i<ramp.length;i++) if(P.luma(ramp[i])<=P.luma(ramp[i-1])) bad.push(k+':'+i)
              if(ramp.some(c=>c.some(v=>!(v>=0&&v<=255)))) bad.push(k+':range')
            }
            res.zones.push({id:zone.id,bad,ground:pal.ground,path:pal.path,beach:pal.beach,
              pathMid:P.toHex(pal.ramps[pal.path][3]),groundMid:P.toHex(pal.ramps.ground[3]),land:zone.look.land})
          }
          // Hue shift: dark greens lean towards cold (225 degrees), light ones towards warm (52 degrees).
          const g=P.ramp('#5a9a4a'), hue=c=>P.rgbToHsl(c)[0], gap=(a,b)=>Math.abs(((a-b+540)%360)-180), base=hue(P.parseHex('#5a9a4a'))
          res.hue=[gap(hue(g[0]),P.COOL)<gap(base,P.COOL), gap(hue(g[5]),P.WARM)<gap(base,P.WARM), P.toHex(g[3])]
          out(res)""")
        self.assertEqual('#9cc76e', r['hex'])
        self.assertEqual([True, True], r['hue'][:2])
        # The base colour is step 3.
        self.assertEqual('#5a9a4a', r['hue'][2])
        kinds = {z['id']: z for z in r['zones']}
        for z in r['zones']:
            self.assertEqual([], z['bad'], z['id'])
        self.assertEqual('snow', kinds['north_wind']['ground'])
        self.assertEqual('sand', kinds['white_sand']['ground'])
        self.assertEqual('grass', kinds['persimmon_lane']['ground'])
        self.assertEqual('cobble', kinds['tide_town']['path'])
        self.assertEqual(2, kinds['tide_town']['beach'])
        self.assertFalse(kinds['red_rock_valley']['beach'])
        # Road and ground must be easy to tell apart: the middle steps are at least 36 apart in
        # RGB, and keep at least 80% of the contrast of the older single road colour #e6be79
        # (counted up to 80).
        rgb = lambda h: [int(h[i:i + 2], 16) for i in (1, 3, 5)]
        dist = lambda a, b: sum((p - q) ** 2 for p, q in zip(rgb(a), rgb(b))) ** .5
        for z in r['zones']:
            d = dist(z['pathMid'], z['groundMid'])
            self.assertGreaterEqual(d, 36, z['id'])
            self.assertGreaterEqual(d, min(80, .8 * dist('#e6be79', z['land'])), z['id'])

    def test_every_zone_renders(self):
        r = self.run_node("""
          const res=[]
          for(const zone of zones){
            const m=T.buildModel(zone.rows,zone.look), H=zone.rows.length, W=zone.rows[0].length
            let opaque=true, chunks=0
            for(let cy=0;cy<Math.ceil(H/8);cy++) for(let cx=0;cx<Math.ceil(W/8);cx++){
              const c=T.renderChunk(m,cx*8,cy*8)
              if(c.w!==192||c.h!==192) throw Error('size')
              for(let i=3;i<c.data.length;i+=4) if(c.data[i]!==255){opaque=false;break}
              chunks++
            }
            T.shimmerAtlas(m); T.foamAtlas(m)
            const L=zone.look, pal=m.pal
            for(let n=0;n<4;n++){
              const t=L.pine?F.pineSprite(pal,{seed:L.seed,n,frost:!!L.frost}):F.treeSprite(pal,{seed:L.seed,n,maple:n===1})
              const k=F.rockSprite(pal,{seed:L.seed,n,frost:!!L.frost,moss:!L.soil,crystal:!!L.crystal||n===0})
              if(!t.data.some(v=>v) || !k.data.some(v=>v)) throw Error('empty sprite')
            }
            // How each rock cell is drawn: a standing stone (boulder), or a centre pixel from the cliff colours (cliff).
            const cliff=new Set(), r=m.pal.ramps.cliff
            for(let i=0;i<r.length;i++) for(const o of [r[Math.max(0,i-1)],r[Math.min(r.length-1,i+1)],r[i]])
              cliff.add(r[i].map((v,n)=>o===r[i]?v:(v+o[n])>>1).join())
            const boulder=[], cliffy=[]
            for(let y=0;y<H;y++) for(let x=0;x<W;x++) if(zone.rows[y][x]==='R'){
              if(T.drawsBoulder(m,x,y)) boulder.push([x,y])
              const c=T.renderChunk(m,x,y,1,1).data, k=(12*24+12)*4
              if(cliff.has([c[k],c[k+1],c[k+2]].join())) cliffy.push([x,y])
            }
            res.push({id:zone.id,chunks,opaque,boulder,cliffy})
          }
          out(res)""", timeout=300)
        self.assertEqual(regions.OUTDOORS, len(r))
        for z, zone in zip(r, range(regions.OUTDOORS)):
            self.assertEqual(48, z['chunks'], z['id'])
            self.assertTrue(z['opaque'], z['id'])
            rows = regions.MAPS[zone]['rows']
            rocks = {(x, y) for y, row in enumerate(rows) for x, k in enumerate(row) if k == 'R'}
            boulder = {tuple(p) for p in z['boulder']}
            cliffy = {tuple(p) for p in z['cliffy']}
            # Every rock cell looks like rock: either a standing stone or cliff terrain, never
            # empty ground.
            self.assertEqual(set(), rocks - boulder - cliffy, z['id'])
            # Stones the server lets players search (one free neighbour, see field/interact.py)
            # always have a standing stone, so players see where to press.
            searchable = {(x, y) for x, y in rocks
                          if any(0 <= b < len(rows) and 0 <= a < len(rows[0]) and rows[b][a] in regions.PASSABLE
                                 for a, b in regions.neighbours(x, y))}
            self.assertEqual(set(), searchable - boulder, z['id'])

    def test_chunks_join_without_seams(self):
        # Drawing 16x16 cells at once, as 8x8 blocks or as 4x4 pieces gives exactly the same
        # pixels: shadows, bridge shadows and soft grass edges must not break at a block edge.
        # Uses the middle of every zone, and one more place in zones with a bridge that lies on
        # the last row of a block.
        spots = []
        for z in range(regions.OUTDOORS):
            rows = regions.MAPS[z]['rows']
            spots.append((z, 16, 16))
            hit = next(((x // 8 * 8, y // 8 * 8) for y, row in enumerate(rows) for x, k in enumerate(row)
                        if k == '+' and y % 8 == 7 and y + 1 < len(rows) and rows[y + 1][x] == '~'
                        and x // 8 * 8 + 16 <= len(row) and y // 8 * 8 + 16 <= len(rows)), None)
            if hit:
                spots.append((z, hit[0], hit[1]))
        self.assertGreater(len(spots), regions.OUTDOORS)
        r = self.run_node("""
          const spots=%s, res=[], models={}
          for(const [z,cx,cy] of spots){
            const m=models[z]||(models[z]=T.buildModel(zones[z].rows,zones[z].look,zones[z].look.seed))
            const big=T.renderChunk(m,cx,cy,16,16).data
            let diff=0
            // 8x8 is a cached block and 4x4 a piece of one (chunkStep in field.js); both have to add up to the whole.
            for(const q of [8,4]) for(let oy=0;oy<16;oy+=q) for(let ox=0;ox<16;ox+=q){
              const s=T.renderChunk(m,cx+ox,cy+oy,q,q).data, w=q*24
              for(let y=0;y<w;y++) for(let x=0;x<w;x++) for(let n=0;n<4;n++)
                if(s[(y*w+x)*4+n]!==big[((y+oy*24)*384+x+ox*24)*4+n]) diff++
            }
            res.push([zones[z].id,cx,cy,diff])
          }
          out(res)""" % json.dumps(spots), timeout=300)
        for zid, cx, cy, diff in r:
            self.assertEqual(0, diff, (zid, cx, cy))

    def test_served_to_pages(self):
        # New browser files have to be in resources.FILES, or the packaged pages miss them
        # (resources only needs the standard library to read the list).
        text = (Path(__file__).resolve().parents[1] / 'server/transport/resources.py').read_text()
        for name in ('palette.js', 'terrain.js', 'terrain_worker.js', 'flora.js', 'world.js'):
            self.assertIn("'%s'" % name, text)


if __name__ == '__main__':
    unittest.main()
