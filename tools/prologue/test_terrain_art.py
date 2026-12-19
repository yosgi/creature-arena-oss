"""野外地形像素管线（web/palette.js、web/terrain.js、web/flora.js）：确定性、47 块自动拼接的位掩码映射、色阶、每片野外都能渲染。

只用标准库；需要 node（没装就跳过）。地图和外观直接从 regions.py 取，写到临时文件里给 node 读。
"""
import json
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

import regions

WEB = Path(__file__).resolve().parent / 'web'


def reference_blob():
    """独立的参考实现：角位只有两条相邻边都在时才保留；返回 (47 种掩码, 256 → 下标)。"""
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
        # neighbourMask 的位序（N NE E SE S SW W NW）和掩码位一致。
        self.assertEqual(index, r['viaNeighbours'])
        self.assertEqual(index[255], r['full'])
        self.assertEqual(0, index[0])
        # 只多一个孤立的角（相邻两边不全在）不改变形状。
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
            // 竖直走廊（N、S 连着，E、W 断开）上下叠起来接缝一致；水平走廊左右接缝一致。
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
            res.zones.push({id:zone.id,bad,ground:pal.ground,path:pal.path,beach:pal.beach})
          }
          // 色相偏移：草绿色阶的暗部更靠近冷色（225°），亮部更靠近暖色（52°）。
          const g=P.ramp('#5a9a4a'), hue=c=>P.rgbToHsl(c)[0], gap=(a,b)=>Math.abs(((a-b+540)%360)-180), base=hue(P.parseHex('#5a9a4a'))
          res.hue=[gap(hue(g[0]),P.COOL)<gap(base,P.COOL), gap(hue(g[5]),P.WARM)<gap(base,P.WARM), P.toHex(g[3])]
          out(res)""")
        self.assertEqual('#9cc76e', r['hex'])
        self.assertEqual([True, True], r['hue'][:2])
        # 基色就放在第 3 级。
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
            // 立着的石块只画在可走格子旁边：每个能翻找的石块（身边有可走格子）都还有石块精灵。
            let lost=0
            for(let y=0;y<H;y++) for(let x=0;x<W;x++) if(zone.rows[y][x]==='R'){
              const reach=[-1,0,1].some(j=>[-1,0,1].some(i=>'.=+,'.includes(zone.rows[y+j]?.[x+i]??'R')))
              if(reach && !T.needsBoulder(zone.rows,x,y)) lost++
            }
            res.push({id:zone.id,chunks,opaque,lost})
          }
          out(res)""", timeout=300)
        self.assertEqual(regions.OUTDOORS, len(r))
        for z in r:
            self.assertEqual(48, z['chunks'], z['id'])
            self.assertTrue(z['opaque'], z['id'])
            self.assertEqual(0, z['lost'], z['id'])

    def test_served_to_pages(self):
        # 新的前端文件要在 resources.FILES 里，Pages 打包才会带上（resources 只用标准库读文件表）。
        text = (Path(__file__).resolve().parent / 'resources.py').read_text()
        for name in ('palette.js', 'terrain.js', 'flora.js'):
            self.assertIn("'/%s':ROOT/'web/%s'" % (name, name), text)


if __name__ == '__main__':
    unittest.main()
