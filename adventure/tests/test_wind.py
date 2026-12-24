"""Wind and clouds on a fair day (web/wind.js, web/weather.js): a few soft things fixed to the
world, never a screen full of strokes that would read as rain, and no hard edge in a split screen.
"""
import json
import shutil
import subprocess
import unittest
from pathlib import Path

WEB = Path(__file__).parents[1]/'web'
# Fake canvas that notes where rectangles, lines and pictures go, how strong and with what colour.
FAKE = '''
let log=[],made=0
const ctx=()=>new Proxy({},{get:(o,k)=>k in o?o[k]:/Gradient$/.test(k)?()=>({addColorStop(){}}):(...a)=>{
  if(['rect','fillRect','drawImage','lineTo','moveTo','stroke'].includes(k))log.push([k,o.globalAlpha??1,o.fillStyle,...a.filter(v=>typeof v==='number')])},
  set:(o,k,v)=>{o[k]=v;return true}})
globalThis.OffscreenCanvas=class{constructor(w,h){made++;this.width=w;this.height=h}getContext(){return ctx()}}
const c=ctx(), rows=Array.from({length:48},(_,j)=>Array.from({length:64},(_,i)=>i%9===4?'T':(i*j)%3?'.':',').join(''))
const look={particles:'spray',tufts:true}, view={x:300,y:200,w:640,h:400}
const drawn=(f)=>{log=[];f();return log}
'''


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class WindTests(unittest.TestCase):
    def node(self, body):
        script = (f"import * as V from {json.dumps((WEB/'wind.js').as_uri())}\n"
                  f"import * as W from {json.dumps((WEB/'weather.js').as_uri())}\n{FAKE}\n{body}")
        run = subprocess.run(['nice', 'node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=60)
        self.assertEqual(0, run.returncode, run.stderr[-1500:])
        return json.loads(run.stdout)

    def test_wind_is_a_few_curls_and_leaning_grass(self):
        r = self.node('''
let curls=0,frames=0,most=0,grass=0
for(let t=0;t<240;t+=.5){const l=drawn(()=>V.draw(c,rows,look,view,{wet:0,night:0},t));frames++
  const n=l.filter(e=>e[0]==='stroke').length/2;curls+=n;most=Math.max(most,n);grass+=l.filter(e=>e[0]==='rect').length}
const none=(l,e)=>drawn(()=>V.draw(c,rows,l,view,e,9)).length
console.log(JSON.stringify({mean:curls/frames,most,grass:grass/frames,rain:none(look,{wet:.5}),still:none({},{wet:0}),asked:none({wind:true,tufts:true},{wet:0}),made}))''')
        self.assertLess(r['mean'], 2.5)
        self.assertLessEqual(r['most'], 6)
        self.assertGreater(r['mean'], .1)
        self.assertGreater(r['grass'], 10)
        self.assertEqual((0, 0, 0), (r['rain'], r['still'], r['made']))
        self.assertGreater(r['asked'], 0)

    def test_gusts_and_clouds_have_their_place_in_the_world(self):
        # What two cameras both see lies at the same world pixel, whichever of them draws it.
        r = self.node('''
const other={x:420,y:260,w:640,h:400}, seen=(l,k)=>l.filter(e=>k.includes(e[0])&&e[3]>470&&e[3]<900&&e[4]>300&&e[4]<560).map(e=>(e[0]==='lineTo'?[e[0],...e.slice(3)]:e).join()).sort()
let same=0,all=0
for(let t=0;t<120;t+=3){const [a,b]=[view,other].map(v=>seen(drawn(()=>V.draw(c,rows,look,v,{wet:0,night:0},t)),['rect','fillRect','lineTo']))
  all+=a.length;if(JSON.stringify(a)===JSON.stringify(b))same++}
let own=0;V.draw(c,rows,look,view,{wet:0},3,false,()=>{own++;return .5})
console.log(JSON.stringify({same,all,own}))''')
        self.assertEqual(40, r['same'])
        self.assertGreater(r['all'], 100)
        self.assertGreater(r['own'], 10)

    def test_clouds_are_faint_and_never_cut_a_split_screen(self):
        r = self.node('''
const map={rows}, env={t:0,night:0,wet:0,storm:0,clear:1,bow:0,drip:0,snow:0,fair:1}
const clouds=(v,t,apart)=>drawn(()=>W.air(c,map,{},v,{...env,t},{apart})).filter(e=>e[0]==='drawImage'&&e[5]>400&&e[6]>200)
let differ=0,seen=0,most=0,strong=0,alone=0,step=0
for(let t=0;t<900;t+=10){
  const [a,b]=[clouds(view,t,0),clouds({...view},t,0)];if(JSON.stringify(a)!==JSON.stringify(b))differ++
  seen+=a.length;most=Math.max(most,a.length);strong=Math.max(strong,...a.map(e=>e[1]))
  alone+=clouds(view,t,71).length
  if(a.length)for(let d=0;d<70;d++)step=Math.max(step,Math.abs((clouds(view,t,d)[0]?.[1]??0)-(clouds(view,t,d+1)[0]?.[1]??0)))
}
console.log(JSON.stringify({differ,seen,most,strong,alone,step}))''')
        self.assertGreater(r['seen'], 5)
        self.assertLessEqual(r['most'], 3)
        self.assertLess(r['strong'], .2)
        self.assertEqual((0, 0), (r['differ'], r['alone']))
        self.assertLess(r['step'], .02)  # they fade as the halves part, without a jump


if __name__ == '__main__':
    unittest.main()
