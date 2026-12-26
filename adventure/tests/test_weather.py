"""Weather in the picture (web/weather.js): rain comes and goes slowly, thunder matches the
lightning, rainbows are rare, and nothing is added in the illusion or underground.
"""
import json
import shutil
import subprocess
import unittest
from pathlib import Path

from world.regions import Z, zone_look

WEB = Path(__file__).parents[1]/'web'
# Fake canvas that counts the strokes. save and restore must balance, and no coordinate may be
# NaN.
FAKE = '''
let ops=0,depth=0,bad=0
const check=a=>{for(const v of a)if(typeof v==='number'&&!Number.isFinite(v))bad++}
const g={addColorStop(){}}
const ctx=()=>new Proxy({},{get:(o,k)=>k in o?o[k]:k==='save'?()=>{depth++}:k==='restore'?()=>{depth--}:
  /Gradient$/.test(k)?(...a)=>{check(a);return g}:(...a)=>{ops++;check(a)},set:(o,k,v)=>{if(typeof v==='number')check([v]);o[k]=v;return true}})
globalThis.OffscreenCanvas=class{constructor(w,h){this.width=w;this.height=h}getContext(){return ctx()}}
const c=ctx(), view={x:300,y:200,w:640,h:400}
const rows=Array.from({length:48},(_,j)=>Array.from({length:64},(_,i)=>i%9===4?'T':j%11===5?'~':(i*j)%3?'.':'=').join(''))
const map={rows}
'''


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class WeatherTests(unittest.TestCase):
    def node(self, body):
        script = f"import * as W from {json.dumps((WEB/'weather.js').as_uri())}\n{FAKE}\n{body}"
        run = subprocess.run(['nice', 'node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=60)
        self.assertEqual(0, run.returncode, run.stderr[-1500:])
        return json.loads(run.stdout)

    def test_lightning_is_spaced_gentle_and_heard_later(self):
        r = self.node('''
const all=[];for(let k=0;k<2000;k++){const s=W.strikeIn(k);if(s)all.push(s)}
const gaps=all.slice(1).map((s,i)=>s.at-all[i].at)
let peaks=0,top=0,last=0,up=false
for(let i=0;i<30000;i++){const k=W.flashAt(i/50).k;top=Math.max(top,k);if(k>last&&!up){up=true;peaks++}else if(k<last)up=false;last=k}
const span=all.filter(s=>s.at<600).length
console.log(JSON.stringify({n:all.length,gap:Math.min(...gaps),late:Math.min(...all.map(s=>s.heard-s.at)),far:Math.max(...all.map(s=>s.heard-s.at)),
 near:Math.max(...Array.from({length:500},(_,k)=>W.strikeIn(k,true)?.dist||0)),dist:Math.min(...all.map(s=>s.dist)),top,peaks,span,bolts:all.filter(s=>s.bolt).length}))''')
        self.assertGreater(r['n'], 1300)
        self.assertGreaterEqual(r['gap'], 6)  # no flashes in a row
        self.assertGreater(r['late'], 1)  # distant thunder: the light comes first
        self.assertLess(r['far'], 4.5)
        self.assertLess(r['near'], r['dist'])  # closer when Raikou is there
        self.assertLessEqual(r['top'], 1)
        # each bolt lights up once, without flicker
        self.assertLessEqual(abs(r['peaks']-r['span']), 1)
        self.assertTrue(r['n']*.1 < r['bolts'] < r['n']*.6)

    def test_every_thunder_is_heard_exactly_once(self):
        r = self.node('''
const want=[];for(let k=9;k<400;k++){const s=W.strikeIn(k);if(s&&s.heard>=110&&s.heard<4000)want.push(s.slot)}
const got=[];for(let t=110;t<4000;t+=.13)for(const s of W.rumbles(t,Math.min(4000,t+.13)))got.push(s.slot)
console.log(JSON.stringify([want.sort((a,b)=>a-b),got.sort((a,b)=>a-b)]))''')
        self.assertEqual(r[0], r[1])

    def test_rain_starts_and_stops_gradually_and_ground_dries_slowly(self):
        r = self.node('''
const at=(sky,t,o={})=>W.sense(0,{sky,minutes:720,look:{},...o},t,1000+t)
at('晴',0);const out={start:at('雷雨',.1).wet}
let t=.1,e;const run=(sky,s)=>{for(const end=t+s;t<end;)e=at(sky,t+=.1);return e}
out.half=run('雷雨',2).wet;out.full=run('雷雨',40).wet;out.soak=e.soak
out.stopping=run('晴',1).wet;out.dry=run('晴',20).wet;out.stillWet=e.soak;out.gone=run('晴',120).soak
W.reset();out.join=at('小雨',500).wet
out.cave=at('雷雨',500.1,{look:{roof:true}}).wet;out.room=at('雷雨',500.2,{indoor:true}).wet;out.quiet=at('雷雨',500.3,{quiet:true}).wet
out.faded=at('小雨',500.4,{strength:0}).wet
console.log(JSON.stringify(out))''')
        self.assertLess(r['start'], .06)
        self.assertTrue(.3 < r['half'] < .9)
        self.assertGreater(r['full'], .97)
        self.assertGreater(r['stopping'], .5)
        self.assertEqual(0, r['dry'])
        self.assertGreater(r['soak'], .9)
        self.assertGreater(r['stillWet'], .5)
        self.assertEqual(0, r['gone'])
        self.assertGreater(r['join'], .3)  # joined halfway: it was already raining outside
        self.assertEqual([0, 0, 0, 0], [r[k] for k in ('cave', 'room', 'quiet', 'faded')])

    def test_rainbow_comes_sometimes_by_day_after_real_rain(self):
        r = self.node('''
const after=(minutes,wall,rain=60,look={},brief=false)=>{W.reset();let top=0,t=0;const go=(sky,s)=>{for(const end=t+s;t<end;t+=.25)top=Math.max(top,W.sense(0,{sky,minutes,look,brief:brief&&sky!=='晴'},t,wall).bow)}
 go('晴',1);go('小雨',rain);const wet=top;go('晴',40);const seen=top;go('晴',60);top=0;go('晴',2);return [wet,seen,top]}
const days=Array.from({length:60},(_,k)=>after(720,k*60+5))
console.log(JSON.stringify({days,yes:Array.from({length:60},(_,k)=>W.bowComes(k*60+5)),
 night:Array.from({length:12},(_,k)=>after(1380,k*60+5)[1]),brief:Array.from({length:12},(_,k)=>after(720,k*60+5,8)[1]),lake:Array.from({length:60},(_,k)=>after(720,k*60+5,60,{},true)[1]),snow:Array.from({length:12},(_,k)=>after(720,k*60+5,60,{particles:'snow'})[1])}))''')
        seen = [d[1] > .9 for d in r['days']]
        self.assertEqual(r['yes'], seen)
        self.assertTrue(8 < sum(seen) < 28, sum(seen))  # a surprise has to be rare
        self.assertEqual({0}, {d[0] for d in r['days']})  # none while it rains
        self.assertEqual({0}, {d[2] for d in r['days']})  # faded after a while
        # none after the rain that Suicune brought either
        self.assertEqual({0}, set(r['night']+r['brief']+r['lake']+r['snow']))

    def test_every_sky_draws_cleanly_on_every_kind_of_land(self):
        looks = {k: zone_look(Z(k)) for k in ('tide_town', 'starfall_lake', 'evergreen_wood', 'north_wind', 'white_sand',
                                              'red_rock_valley', 'moonview_cave', 'fog_harbor', 'windmill_meadow', 'thunder_gorge')}
        r = self.node('const looks='+json.dumps(looks)+'''
const cost={}
for(const [k,look] of Object.entries(looks))for(const sky of ['晴','薄雾','小雨','阵雨','雷雨'])for(const minutes of [390,720,1050,1380])for(const low of [false,true]){
  W.reset();let most=0
  for(let n=0;n<8;n++){const e=W.sense(0,{sky,look,minutes,near:true},n*.7,3000+n*1.3);ops=0
    W.ground(c,map,look,view,e,{low});W.air(c,map,look,view,e,{low});W.panes(c,[[1,1,7,11]],W.sense(1,{sky,look,minutes,indoor:true},n*.7,3000+n*1.3));most=Math.max(most,ops)}
  const id=sky+(low?' low':'');cost[id]=Math.max(cost[id]||0,most)
  if(k==='moonview_cave'&&most>25)bad++
}
console.log(JSON.stringify({bad,depth,cost,storm:W.drops({w:452,h:282},{wet:1}),drizzle:W.drops({w:452,h:282},{wet:W.RAIN['小雨']}),wide:W.drops({w:900,h:560},{wet:1})}))''')
        self.assertEqual((0, 0), (r['bad'], r['depth']))
        # A thunderstorm used to have 240 drops and light rain 132, whatever the size of the
        # picture. A single view now has less than half of that, and the widest merged one no more
        # than before plus the few near drops.
        self.assertLess(sum(r['storm']), 121)
        self.assertLess(sum(r['wide']), 270)
        self.assertLess(sum(r['drizzle']), 66)

    def test_mist_is_dark_at_night_and_changes_smoothly(self):
        r = self.node('''
let log=[],made=0
const kinds=new Map(), old=OffscreenCanvas
globalThis.OffscreenCanvas=class extends old{constructor(w,h){super(w,h);made++}}
const pen={globalAlpha:1,fillStyle:''}
const spy=new Proxy(pen,{get:(o,k)=>k in o?o[k]:k==='fillRect'?(x,y,w,h)=>{if(w===view.w&&h===view.h)log.push([o.fillStyle,o.globalAlpha])}:
  k==='drawImage'?(im,x,y,w,h)=>{if(w===300&&h===110){if(!kinds.has(im))kinds.set(im,kinds.size);log.push([kinds.get(im),o.globalAlpha])}}:
  /Gradient$/.test(k)?()=>g:()=>{},set:(o,k,v)=>{o[k]=v;return true}})
const at=minutes=>{W.reset();const e=W.sense(0,{sky:'薄雾',minutes},0,3000);log=[];W.air(spy,map,{},view,e);const sum={};for(const [k,a] of log)sum[k]=(sum[k]||0)+a;return sum}
at(0);at(720)
const before=made, day=[];for(let m=0;m<1440;m++)day.push(at(m))
console.log(JSON.stringify({noon:at(720),early:at(430),night:at(1320),dusk:at(1080),day,made:made-before,kinds:kinds.size}))''')
        self.assertEqual((0, 2), (r['made'], r['kinds']), 'two pictures of a puff, none made while the hours pass')
        for light in (r['noon'], r['early']):  # by day as it always was: one veil, seven puffs
            self.assertEqual(['#ccdbe3', .17], [next(k for k in light if k[0] == '#'), light['#ccdbe3']])
            self.assertEqual(2, len(light))
            self.assertAlmostEqual(7*.34, next(v for k, v in light.items() if k[0] != '#'))
        self.assertEqual([.1], [v for k, v in r['night'].items() if k[0] == '#'])
        self.assertNotIn('#ccdbe3', r['night'])
        self.assertEqual(4, len(r['dusk']), 'at dusk both are there')
        for one, two in zip(r['day'], r['day'][1:]+r['day'][:1]):  # no jump from one minute to the next
            for k in {*one, *two}:
                self.assertLess(abs(one.get(k, 0)-two.get(k, 0)), .025, (k, one, two))

    def test_snow_region_calls_it_snow(self):
        r = self.node("const s={particles:'snow'};console.log(JSON.stringify([W.skyName('小雨',s),W.skyName('雷雨',s),W.skyName('晴',s),W.skyName('小雨',{})]))")
        self.assertEqual(['小雪', '大雪', '晴', '小雨'], r)
        self.assertEqual([True, True], [zone_look(Z(k)).get('roof') for k in ('moonview_cave', 'sand_halls')])


if __name__ == '__main__':
    unittest.main()
