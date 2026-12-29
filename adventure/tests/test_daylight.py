"""The light of the hour (web/daylight.js, web/lighting.js): four moods without jumps, people stay
readable at every hour, and lamps are lit in the evening one after the other."""
import json
import shutil
import subprocess
import unittest
from pathlib import Path

WEB = Path(__file__).parents[1]/'web'
# A canvas that records what is painted on the picture itself.
FAKE = '''
globalThis.made=0
const context=log=>new Proxy({},{get:(o,k)=>k in o?o[k]:/Gradient$/.test(k)?()=>({addColorStop(at,c){if(/NaN|undefined/.test(at+c))throw Error('bad stop '+c)}}):
  (...a)=>{for(const v of a)if(typeof v==='number'&&!Number.isFinite(v))throw Error(k+' '+a);log.push([k,o.globalCompositeOperation,o.globalAlpha,...a.map(v=>typeof v==='object'?'image':v)])},set:(o,k,v)=>{o[k]=v;return true}})
globalThis.OffscreenCanvas=class{constructor(w,h){if(!(w>0&&h>0))throw Error('empty canvas');made++;this.width=w;this.height=h}getContext(){return this.c||=context([])}}
const view={x:300,y:200,w:640,h:360}
'''


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class DaylightTests(unittest.TestCase):
    def node(self, body):
        script = (f"import * as D from {json.dumps((WEB/'daylight.js').as_uri())}\n"
                  f"import * as L from {json.dumps((WEB/'lighting.js').as_uri())}\n{FAKE}\n{body}")
        run = subprocess.run(['nice', 'node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=60)
        self.assertEqual(0, run.returncode, run.stderr[-1500:])
        return json.loads(run.stdout)

    def test_snow_is_pale_at_night(self):
        """A white mountain was as blue as the sea: now its ground, #e4eef1 by day, is about #a9b7ce."""
        land, moon = self.node("const m=D.moodAt(1380,D.blank(),{look:{particles:'snow'}});console.log(JSON.stringify([m.land,m.moon]))")
        for day, k, haze, want in zip((228, 238, 241), land, moon, (0xa9, 0xb7, 0xce)):
            self.assertAlmostEqual(want, day*k+haze, delta=6)

    def test_an_evening_of_the_map_has_its_sun_in_the_west(self):
        early, usual = self.node("const m=o=>D.moodAt(500,D.blank(),o);console.log(JSON.stringify([m({sky:{k:1,twilight:1,night:.24}}),m({})]))")
        self.assertFalse(early['morning'])
        self.assertTrue(usual['morning'])
        self.assertGreater(early['shade'], .2)

    def test_the_day_has_four_moods(self):
        dawn, noon, gold, rose, night = self.node('''
console.log(JSON.stringify([6,12,17,18.2,23].map(h=>{const m=D.moodAt(h*60);return {...m,plain:D.plain(m)}})))''')
        self.assertTrue(noon['plain'])
        self.assertEqual([[1, 1, 1], [0, 0, 0]], [noon['land'], noon['moon']])
        for m in (dawn, gold, rose, night):
            self.assertFalse(m['plain'])
        # Dawn is cool, the evening first golden and then rosy, the night blue.
        self.assertGreater(dawn['land'][2], dawn['land'][0])
        self.assertGreater(gold['land'][0], gold['land'][1])
        self.assertGreater(gold['land'][1], gold['land'][2])
        self.assertGreater(rose['land'][2], rose['land'][1])
        self.assertGreater(night['land'][2], 1.5*night['land'][1])
        # Yellow sand and brown roads lean to blue in the moonlight too, not to grey or green.
        for r, g, b in ((239, 208, 139), (205, 165, 105)):
            red, green, blue = [255-(255-c*m)*(1-moon/255) for c, m, moon in zip((r, g, b), night['land'], night['moon'])]
            self.assertGreater(blue, green*1.06)
            self.assertGreater(blue, red*1.12)
        # Long shadows fall to the other side in the morning, and there are none at noon or night.
        self.assertTrue(dawn['morning'] and dawn['shade'] > .1 and not gold['morning'] and gold['shade'] > .2)
        self.assertEqual([0, 0], [noon['shade'], night['shade']])
        # The sea carries the sunset.
        self.assertGreater(gold['band'][3]+gold['shine'][3], .7)

    def test_nothing_jumps_within_a_day(self):
        worst = self.node('''
const flat=m=>[...m.moon.map(v=>v/255),...m.land,...m.water,...['shine','band','sun'].flatMap(k=>[m[k][3],...m[k].slice(0,3).map(v=>v/255*m[k][3])]),m.shade]
let worst=0
for(const o of [{}, {clear:0}, {rain:1,clear:0}, {look:{lava:true}}, {look:{lava:true,night:[.38,.51,.87]}}, {look:{particles:'snow'}}, {look:{fog:true}}, {look:{roof:true}}, {indoor:true}, {sky:{k:.5,twilight:1,night:.24}}]) {
  let last=null
  // Past midnight too; one step is one minute of the game, a third of a second.
  for(let t=0;t<=1441;t++){const now=flat(D.moodAt(t%1440,D.blank(),o)); if(last)now.forEach((v,i)=>{worst=Math.max(worst,Math.abs(v-last[i]))}); last=now}
}
// A story's own evening comes with the distance.
let last=null
for(let k=0;k<=1.0001;k+=.02){const now=flat(D.moodAt(720,D.blank(),{sky:{k,twilight:1,night:.24}})); if(last)now.forEach((v,i)=>{worst=Math.max(worst,Math.abs(v-last[i]))}); last=now}
console.log(worst)''')
        self.assertLess(worst, .025)

    def test_people_and_texts_stay_readable_at_every_hour(self):
        low = self.node('''
// Skin, a dark outline and the colour of names, seen in the light of the hour without any lamp.
const lin=v=>(v/=255)<=.03928?v/12.92:((v+.055)/1.055)**2.4, lum=c=>.2126*lin(c[0])+.7152*lin(c[1])+.0722*lin(c[2])
const ratio=(a,b)=>{const [x,y]=[lum(a),lum(b)].sort((p,q)=>q-p);return (x+.05)/(y+.05)}
let light=9,skin=9,name=9
for(const o of [{}, {clear:0,rain:1}, {look:{lava:true}}, {look:{lava:true,night:[.38,.51,.87]}}, {look:{particles:'snow'}}, {look:{fog:true},clear:.4}, {look:{roof:true}}, {indoor:true}])
  for(let t=0;t<1440;t+=5){const {land:m,moon}=D.moodAt(t,D.blank(),o), seen=c=>c.map((v,i)=>255-(255-v*m[i])*(1-moon[i]/255))
    light=Math.min(light,m[0]*.3+m[1]*.59+m[2]*.11); skin=Math.min(skin,ratio(seen([236,188,150]),seen([38,28,40]))); name=Math.min(name,ratio(seen([255,229,138]),seen([19,45,55])))}
console.log(JSON.stringify({light,skin,name}))''')
        self.assertGreater(low['light'], .38)
        self.assertGreater(low['skin'], 2.8)  # in pouring rain at midnight, away from every lamp
        self.assertGreater(low['name'], 3)

    def test_the_orange_of_the_evening_stays_for_a_while(self):
        orange, coloured = self.node("""
const all=Array.from({length:1440},(_,t)=>D.moodAt(t)).filter(m=>!m.morning)
console.log(JSON.stringify([all.filter(({land:[r,g,b]})=>r>.98&&g<.9&&b<.72).length,all.filter(({land:[r,g,b]})=>r>g*1.15&&r>.8).length]))""")
        self.assertGreater(orange, 60)  # minutes of the game, each a real second
        self.assertGreater(coloured, 115)

    def test_the_small_map_takes_a_light_touch_of_the_hour(self):
        noon, evening, night, cave_evening, cave_night = self.node("""
const rgb=(t,look)=>{const c=D.mapLight(t,look);return c&&c.match(/\\d+/g).map(Number)}
console.log(JSON.stringify([rgb(720),rgb(1060),rgb(1320),rgb(1060,{roof:true}),rgb(1320,{roof:true})]))""")
        self.assertIsNone(noon)
        self.assertGreater(evening[0], evening[2]+30)
        self.assertGreater(night[2], night[0]+40)
        self.assertGreater(min(night), 150)  # roads and water are still told apart
        self.assertTrue(cave_evening is None or max(cave_evening)-min(cave_evening) < 40, cave_evening)
        self.assertLess(max(cave_night), 255)
        # Only the land is tinted, before the marks and dots are drawn.
        code = (WEB/'signs.js').read_text(encoding='utf-8')
        self.assertLess(code.index('if(o.light)'), code.index('// Exits and doors.'))

    def test_the_moon_gives_a_night_depth_without_making_it_darker(self):
        r = self.node("""
// A canvas that knows how strong each soft spot is and where it lies.
let spots=[],cleared=0
class Fake{constructor(w,h){this.width=w;this.height=h;const c={at:[0,0,0,0],setTransform(a,b,d,e,x,y){this.at=[a,e,x,y]},fillRect(){const s=this.fillStyle,v=s.at?0:s.match(/[\\d.]+/g).map(Number);spots.push(v?{color:v.slice(0,3),k:v[3]}:{color:s.color,k:s.k,at:this.at})},
  createRadialGradient(){const q={at:1,addColorStop(at,s){if(!at){const v=s.match(/[\\d.]+/g).map(Number);q.k=v[3];q.color=v.slice(0,3)}}};return q},drawImage(){cleared++}};this.getContext=()=>c}}
globalThis.OffscreenCanvas=Fake
const {moonField}=await import(%s), rows=Array.from({length:24},(_,j)=>Array.from({length:32},(_,i)=>i<5&&j<8?'T':j===15?'=':'.').join(''))
const steps=moonField(rows,[[500,200,60,120]],{image:{}})
let field=null,parts=0,most=0
while(!field){const n=spots.length,q=steps.next();parts++;most=Math.max(most,spots.length-n);field=q.done?q.value:null}
// The light of the map cell by cell, laid over each other as on the canvas.
const seen=(x,y)=>{let c=[122,149,226];for(const {color,k,at} of spots){const [a,e,u,v]=at||[1e9,1e9,0,0], d=Math.hypot((x/6-u)/a,(y/6-v)/e);if(d<1){const p=k*(1-d*d)**1.5;c=c.map((n,i)=>n*(1-p)+color[i]*p)}}return c}
const lum=c=>(c[0]*.3+c[1]*.59+c[2]*.11)/255, all=[]
for(let y=6;y<24*24;y+=12)for(let x=6;x<32*24;x+=12)all.push(lum(seen(x,y)))
const {land}=D.moodAt(1320), before=lum(land.map(v=>v*255))
const lay=o=>{const log=[];const out=[];const paint=L.createLighting();const spy=[];const C=globalThis.OffscreenCanvas;globalThis.OffscreenCanvas=class{constructor(w,h){this.width=w;this.height=h}getContext(){return this.c||=context(spy)}}
  field.image.moon=1;paint(context(log),view,{layers:{moon:field},...o});globalThis.OffscreenCanvas=C;return spy.filter(q=>q[0]==='drawImage'&&Math.abs(q.at(-2)-field.w/2)<1).map(q=>q[2])}
console.log(JSON.stringify({parts,most,w:field.w,h:field.h,cleared,least:Math.min(...all)/1,mean:all.reduce((a,b)=>a+b)/all.length/before,
  roof:lum(seen(485,100)),foot:lum(seen(520,195)),crown:lum(seen(4*24+6,7*24-38)),under:lum(seen(4*24+22,7*24+22)),road:lum(seen(20*24,15*24+12)),grass:lum(seen(20*24,18*24+12)),
  night:lay({minutes:1320}),noon:lay({minutes:720}),dusk:lay({minutes:1000}),clouds:lay({minutes:1320,clear:0}),rain:lay({minutes:1320,rain:1})}))""" % json.dumps((WEB/'world/moon_field.js').as_uri()))
        self.assertEqual([32*24, 24*24, 1], [r['w'], r['h'], r['cleared']])  # water keeps its own light
        self.assertGreater(r['least'], .38)
        self.assertTrue(r['parts'] > 1 and r['most'] < 200, r)  # never a whole frame at once
        self.assertTrue(.98 < r['mean'] < 1.12, r['mean'])
        self.assertGreater(r['roof'], r['foot']*1.25)
        self.assertGreater(r['crown'], r['under']*1.25)
        self.assertGreater(r['road'], r['grass']*1.03)
        self.assertEqual([[1], [], [], [], []], [r[k] for k in ('night', 'noon', 'dusk', 'clouds', 'rain')])

    def test_lamps_are_lit_one_after_the_other(self):
        r = self.node('''
const all=Array.from({length:60},(_,i)=>[i*97%1500,i*61%1100]), lit=h=>all.filter(p=>D.lampAt(...p,h*60)>.5).length
const own=all.map(p=>{let n=0;for(let t=720;t<1440;t++)if(D.lampAt(...p,t)>.5){n=t;break}return n})
console.log(JSON.stringify({noon:lit(12),five:lit(17),half:lit(17.8),night:lit(19),late:lit(3),early:lit(5.2),dawn:lit(6),day:lit(6.9),minutes:new Set(own).size,
  same:all.every(p=>D.lampAt(...p,1070)===D.lampAt(...p,1070)),back:all.every(p=>{let last=-1;for(let t=720;t<1440;t++){const v=D.lampAt(...p,t);if(v<last)return false;last=v}return true})}))''')
        self.assertEqual([0, 0, 60, 60, 60, 0], [r[k] for k in ('noon', 'five', 'night', 'late', 'early', 'day')])
        self.assertTrue(15 < r['half'] < 45 and 5 < r['dawn'] < 55, r)
        self.assertGreater(r['minutes'], 25)
        self.assertTrue(r['same'] and r['back'])  # never out again before the morning

    def test_painting_is_the_same_twice_and_makes_nothing_per_frame(self):
        r = self.node('''
const layers={water:{image:new OffscreenCanvas(9,9),w:1536,h:1152},glints:Float32Array.from({length:300},(_,i)=>i%3===0?300+i*2:i%3===1?210+i:i),mirror:l=>({x:l.x,y:l.y+20,h:60,k:.8})}
const lamps=[{x:500,y:300,r:50,color:'#ffd08a'},{x:640,y:330,r:40,color:'#ffbd52'}], me=[{x:600,y:380,r:50,color:'#ffcf94',hand:true}]
const both=(f,c,v,o)=>{f.water(c,v,o);f(c,v,o)}
const film=low=>{const log=[],c=context(log),paint=L.createLighting(()=>low);for(let i=0;i<90;i++)both(paint,c,{...view,x:300+i%40},{minutes:300+i*13,t:i/60,fixed:lamps,lights:me,layers});return log}
const a=film(false),b=film(false),slow=film(true)
const paint=L.createLighting(()=>false),c=context([]),go=i=>both(paint,c,{...view,x:300+i},{minutes:1200,t:i/60,fixed:lamps,lights:me,layers})
go(0);const before=made;for(let i=1;i<200;i++)go(i);const added=made-before
const day=[];both(L.createLighting(),context(day),view,{minutes:720,fixed:lamps,lights:me,layers})
const large=[];for(const m of [360,1040,1092,1320]){const log=[];both(L.createLighting(),context(log),view,{minutes:m,fixed:lamps,lights:me,layers});large.push(log.filter(q=>q[0]==='drawImage'&&q.at(-2)===view.w).length)}
console.log(JSON.stringify({same:JSON.stringify(a)===JSON.stringify(b),n:a.length,slow:slow.length,made:added,day:day.length,large}))''')
        self.assertTrue(r['same'])
        self.assertGreater(r['n'], 200)
        self.assertLess(r['slow'], r['n'])
        self.assertEqual(0, r['day'])  # plain daylight costs nothing
        self.assertEqual(0, r['made'])
        self.assertEqual([3, 3, 3, 3], r['large'])  # the water, the hour's colour and what shines

    def test_a_room_with_its_own_light_gets_nothing_here(self):
        # The rooms of web/rooms light themselves (R.room); painted here as well they would be twice as dark.
        r = self.node('''
const lamps=[{x:500,y:300,r:50,color:'#ffd08a'}], run=own=>{const log=[],from=made;for(const m of [360,1060,1320]){const f=L.createLighting(),o={own,minutes:m,indoor:true,fixed:lamps,lights:lamps,sky:{k:1,twilight:1,night:1}};f.water(context(log),view,o);f(context(log),view,o)}return [log.length,made-from]}
console.log(JSON.stringify({own:run(true),old:run(false)}))''')
        self.assertEqual([0, 0], r['own'])
        self.assertGreater(r['old'][0], 0)
        self.assertIn('light={own:!!R.room,', (WEB/'world.js').read_text())

    # Water as it is seen in the end: the film of light, then the colour of the hour over everything.
    SEEN = """
const seen=(m,base,near)=>{const [r,g,b,a]=L.waterFilm(m,near).match(/[\\d.]+/g).map(Number), film=[r,g,b]
  return base.map((v,i)=>255-(255-(v*(1-a)+film[i]*a)*m.land[i])*(1-m.moon[i]/255))}
"""

    def test_water_at_night_is_dark_and_silver_not_electric(self):
        waters = self.node(self.SEEN+'''const m=D.moodAt(1320)
console.log(JSON.stringify([[49,124,175],[65,183,189],[61,111,127]].map(w=>seen(m,w,0))))''')
        for water in waters:
            self.assertLess((max(water)-min(water))/max(water), .75, water)
            self.assertGreater(max(water), 80)  # still readable for fishing
            self.assertEqual(max(water), water[2])

    def test_only_the_water_shines_not_what_is_in_front_of_it(self):
        r = self.node(self.SEEN+'''
const mask=new OffscreenCanvas(9,9), layers={water:{image:mask,w:1536,h:1152},glints:new Float32Array(0),mirror:()=>null}, touched=[]
const real=OffscreenCanvas.prototype.getContext
OffscreenCanvas.prototype.getContext=function(){const c=real.call(this);return new Proxy(c,{get:(o,k)=>k==='drawImage'?(im,...a)=>{if(im===mask)touched.push(1);return o.drawImage(im,...a)}:o[k],set:(o,k,v)=>{o[k]=v;return true}})}
const f=L.createLighting(), counts=[]
for(const m of [375,1044,1092,1320]){touched.length=0;f(context([]),view,{minutes:m,layers});const after=touched.length;f.water(context([]),view,{minutes:m,layers});counts.push([after,touched.length-after])}
touched.length=0;L.createLighting()(context([]),view,{minutes:1320,layers,look:{lava:true}});const lava=touched.length
// The film is steady over the day, and near and far from the path of the sun.
let worst=0;for(const near of [0,.5,1]){let last=null;for(let t=0;t<1440;t++){const now=seen(D.moodAt(t),[56,128,168],near);if(last)now.forEach((v,i)=>{worst=Math.max(worst,Math.abs(v-last[i]))});last=now}}
const rose=D.moodAt(1092),glow=seen(rose,[56,128,168],1),away=seen(rose,[56,128,168],0)
console.log(JSON.stringify({counts,lava,worst,glow,away}))''')
        self.assertEqual([[0, 1]]*4, r['counts'])
        self.assertEqual(1, r['lava'])  # molten rock keeps its own colour over the finished picture
        self.assertLess(r['worst'], 6)
        self.assertGreater(sum(r['glow']), sum(r['away'])*1.15)  # the path of the sun is still there
        world = (WEB/'world.js').read_text()
        order = [world.index(k) for k in ('fx.lighting.water(', 'groundShadows(c,', 'objects.sort((a,b)', 'fx.lighting(c,view', 'paintTop(c)', 'actions.drawOverhead(c,o.text')]
        self.assertEqual(sorted(order), order)

    def test_people_and_texts_stay_readable_over_water_in_the_path_of_the_sun(self):
        r = self.node(self.SEEN+'''
const lin=v=>(v/=255)<=.03928?v/12.92:((v+.055)/1.055)**2.4, lum=c=>.2126*lin(c[0])+.7152*lin(c[1])+.0722*lin(c[2])
const ratio=(a,b)=>{const [x,y]=[lum(a),lum(b)].sort((p,q)=>q-p);return (x+.05)/(y+.05)}
const out={face:99,path:99,aside:99,text:99}
for(let t=0;t<1440;t+=3){
  // The brightest corner of the sun's glow lies over people and water, never over texts.
  const m=D.moodAt(t), sun=v=>v.map((c,i)=>255-(255-c)*(1-m.sun[i]*m.sun[3]/255)), lit=c=>sun(c.map((v,i)=>255-(255-v*m.land[i])*(1-m.moon[i]/255)))
  const skin=lit([236,188,150]), line=lit([38,28,40])
  out.face=Math.min(out.face,ratio(skin,line))
  for(const base of [[49,124,175],[65,183,189],[61,111,127]])for(const near of [0,.5,1]){
    const water=sun(seen(m,base,near))
    // By day the dark edge stands out from the water, at night the light part does.
    const where=near===1?'path':'aside'
    out[where]=Math.min(out[where],Math.max(ratio(skin,water),ratio(line,water)))
    for(const letter of [[255,229,138],[155,234,255]])out.text=Math.min(out.text,Math.max(ratio(letter,water),ratio([19,45,55],water)))
  }
}
console.log(JSON.stringify(out))''')
        self.assertGreater(r['face'], 3)
        self.assertGreater(r['path'], 2.3)  # as on grass at night
        self.assertGreater(r['aside'], 1.7)  # its edges and dark open water at midnight; the face itself keeps 3
        self.assertGreater(r['text'], 3)

    def test_blue_and_dark_bodies_are_found_on_the_water_at_night(self):
        # Their own colours come close to the water, so the edge of moonlight (moon_rim.js) shows them.
        rim = json.dumps((WEB/'moon_rim.js').as_uri())
        r = self.node(f'const R=await import({rim})\n'+self.SEEN+'''
const lin=v=>(v/=255)<=.03928?v/12.92:((v+.055)/1.055)**2.4, lum=c=>.2126*lin(c[0])+.7152*lin(c[1])+.0722*lin(c[2])
const ratio=(a,b)=>{const [x,y]=[lum(a),lum(b)].sort((p,q)=>q-p);return (x+.05)/(y+.05)}
const hex=[1,3,5].map(i=>parseInt(R.RIM.slice(i,i+2),16)), out={blue:99,dark:99,bare:99,night:99}
for(let t=0;t<1440;t+=3){
  const m=D.moodAt(t), k=R.rimOf(m), lit=c=>c.map((v,i)=>255-(255-v*m.land[i])*(1-m.moon[i]/255))
  for(const base of [[49,124,175],[65,183,189],[61,111,127]]){
    const [r,g,b,a]=L.waterFilm(m,0).match(/[\\d.]+/g).map(Number), film=base.map((v,i)=>v*(1-a)+[r,g,b][i]*a), water=lit(film)
    const edge=lit(film.map((v,i)=>v*(1-k)+hex[i]*k)), line=lit([38,28,40])
    for(const [name,body] of [['blue',[72,144,216]],['dark',[62,66,98]]]){
      const own=Math.max(ratio(lit(body),water),ratio(line,water))
      if(D.moonlight(m)===1)out.bare=Math.min(out.bare,own)
      const best=Math.max(own,ratio(edge,water))
      out[name]=Math.min(out[name],best)
      if(D.moonlight(m)===1)out.night=Math.min(out.night,best)
    }
  }
}
const off=[720,1092].map(t=>R.rimOf(D.moodAt(t))), cave=R.rimOf(D.moodAt(1320,D.blank(),{look:{roof:true}})), room=R.rimOf(D.moodAt(1320,D.blank(),{indoor:true})), lava=R.rimOf(D.moodAt(1320,D.blank(),{look:{lava:true}}))
console.log(JSON.stringify({...out,off,cave,room,lava}))''')
        self.assertLess(r['bare'], 2)  # why the edge is needed
        self.assertGreater(r['night'], 2.2)
        self.assertGreater(min(r['blue'], r['dark']), 1.95)  # the short dusk in between
        self.assertEqual([[0, 0], 0, 0, 0], [r['off'], r['cave'], r['room'], r['lava']])

    # A canvas with real pixels: drawImage without smoothing, scale, alpha and the ways to compose
    # that moon_rim.js uses. Colours are left out: a pixel is [pale?, alpha].
    PIXELS = """
class Pic{constructor(w=9,h=9){this.size(w,h)}size(w,h){this.w=w;this.h=h;this.a=new Float32Array(w*h)}
  get width(){return this.w}set width(v){this.size(v,this.h)}get height(){return this.h}set height(v){this.size(this.w,v)}
  getContext(){return this.c||=new Pen(this)}}
class Pen{constructor(p){Object.assign(this,{canvas:p,globalAlpha:1,globalCompositeOperation:'source-over',k:1})}
  setTransform(a){this.k=a}getTransform(){return {a:this.k}}
  clearRect(x,y,w,h){for(let j=y;j<y+h;j++)for(let i=x;i<x+w;i++)this.canvas.a[j*this.canvas.w+i]=0}
  fillRect(){if(this.globalCompositeOperation!=='source-in')throw Error('fill')}
  drawImage(im,...q){if(q.length===2)q=[0,0,im.w,im.h,...q,im.w,im.h]
    const [sx,sy,sw,sh,x,y,w,h]=q, k=this.k, p=this.canvas
    for(let j=Math.round(y*k);j<Math.round((y+h)*k);j++)for(let i=Math.round(x*k);i<Math.round((x+w)*k);i++){
      if(i<0||j<0||i>=p.w||j>=p.h)continue
      const s=im.a[Math.floor(sy+((j+.5)/k-y)*sh/h)*im.w+Math.floor(sx+((i+.5)/k-x)*sw/w)]*this.globalAlpha, n=j*p.w+i
      p.a[n]=this.globalCompositeOperation==='destination-out'?p.a[n]*(1-s):s+p.a[n]*(1-s)}}}
globalThis.document={createElement:()=>new Pic()}
"""

    def test_the_edge_of_moonlight_never_lies_under_the_body(self):
        # Whoever comes up from below is half transparent: a pale copy behind them bleached them.
        rim = json.dumps((WEB/'moon_rim.js').as_uri())
        got = self.node(self.PIXELS+f"const R=await import({rim})"+"""
const out=[], src=new Pic(16,16); src.bounds={}
for(let j=4;j<13;j++)for(let i=3;i<12;i++)src.a[j*16+i]=1
for(const fine of [1,1.5,2,3]){
  const pic=new Pic(120,120), body=new Pic(120,120), c=pic.getContext(), b=body.getContext()
  c.k=b.k=fine; c.globalAlpha=.4
  R.drawRim({imgs:{fish:src}},c,'fish',.85,0,0,16,16,10,10,13,13)
  b.drawImage(src,0,0,16,16,10,10,13,13)
  let under=0,beside=0,most=0
  pic.a.forEach((v,n)=>{if(v>.01){body.a[n]?under++:beside++;most=Math.max(most,v)}})
  out.push([under,beside>0,Math.round(most*100),c.globalAlpha])
}
console.log(JSON.stringify(out))""")
        for fine, (under, beside, most, alpha) in zip((1, 1.5, 2, 3), got):
            with self.subTest(fine):
                # Half pixels may round to the wrong side of the outline, never further in.
                self.assertLessEqual(under, 0 if fine != 1.5 else 20)
                self.assertEqual([True, 34, .4], [beside, most, alpha])

    def test_the_edge_of_a_shiny_one_belongs_to_the_same_moment_of_its_walk(self):
        # art.sprite has a pace of its own (6 or 10 pictures a second).
        mounts = json.dumps((WEB/'mounts.js').as_uri())
        got = self.node(self.PIXELS+"globalThis.document.documentElement={lang:'zh'}\n"+f"const M=await import({mounts})"+"""
const bad=[], none=()=>{}, im=new Pic(320,64); im.bounds={mid:16,bottom:30,width:20,height:20}
let edge, shown
const c=new Proxy({globalAlpha:1,drawImage:(p,...q)=>{if(p.edged)edge=p.edged}},{get:(o,k)=>k in o?o[k]:k==='getTransform'?()=>({a:1}):none,set:(o,k,v)=>(o[k]=v,true)})
const real=Pen.prototype.drawImage
Pen.prototype.drawImage=function(p,...q){if(q.length===8)this.canvas.edged=[q[0]/32];return real.call(this,p,...q)}
for(const walk of [0,1])for(let n=0;n<60;n++){
  const art={imgs:{fishIdle:im,fishWalk:im},sheets:{fishIdle:[32,32,10],fishWalk:[32,32,10]},oval:none,glow:none,
    sprite:(id,x,y,face,anim,up,phase)=>{shown=Math.floor(phase*(anim==='Idle'?6:10))%10}}
  M.drawSwimmer(art,c,{k:'fish'},[n,'k',0,0,0,walk,0,0,0,0,0,0,0,1,true],0,0,n*.173,0,true,.02,.8)
  if(edge?.[0]!==shown)bad.push([walk,n,edge,shown])
}
console.log(JSON.stringify(bad))""")
        self.assertEqual([], got)

    def test_maps_are_painted_anew_when_the_view_grows_or_a_light_moves(self):
        r = self.node('''
let fills=0
OffscreenCanvas.prototype.getContext=function(){return this.c||=new Proxy(context([]),{get:(o,k)=>k==='fillRect'?()=>{fills++}:o[k],set:(o,k,v)=>{o[k]=v;return true}})}
const f=L.createLighting(), o={minutes:1320}, run=(v,lights=[])=>{const before=fills;f(context([]),v,{...o,lights});return fills>before}
const first=run(view), still=run(view), grown=run({...view,w:view.w*1.08,h:view.h*1.08}), again=run({...view,w:view.w*1.08,h:view.h*1.08})
const count=move=>{const g=L.createLighting();let n=0;for(let i=0;i<60;i++){const b=fills;g(context([]),view,{...o,lights:[{x:400+(move?i:0),y:300,r:40,strength:1}]});if(fills>b)n++}return n}
console.log(JSON.stringify({first,still,grown,again,rest:count(false),drive:count(true)}))''')
        self.assertEqual([True, False, True, False], [r[k] for k in ('first', 'still', 'grown', 'again')])
        self.assertLessEqual(r['rest'], 11)
        self.assertGreaterEqual(r['drive'], 20)

    def test_every_thing_can_say_how_long_its_shadow_is(self):
        # Shadows wait for missing pictures, so a kind without one must not hold up the others.
        from world import map_detail
        kinds = sorted({t[0] for name in map_detail.PROPS for t in map_detail.look(name)['things']} | {'no_such_thing'})
        self.assertIn('oak', kinds)
        r = self.node(f"""
globalThis.document={{createElement:()=>({{getContext:()=>({{putImageData(){{}}}})}})}}
globalThis.ImageData=class{{}}
const M=await import({json.dumps((WEB/'map_detail.js').as_uri())}), P=await import({json.dumps((WEB/'map_props.js').as_uri())}), out={{}}
for(const kind of [...new Set([...{json.dumps(kinds)},...P.KINDS])]){{
  const before=M.heightOf(kind)
  if(before===undefined){{const s=P.propSprite(kind,0);M.baked(kind+':0',s)}}
  out[kind]=[before===undefined,M.heightOf(kind)]
}}
console.log(JSON.stringify(out))""")
        for kind, (waits, size) in r.items():
            self.assertTrue(size is None or len(size) == 2 and min(size) > 0, (kind, size))
        self.assertEqual([False, None], r['no_such_thing'])  # it never gets a picture: nothing to wait for
        self.assertGreater(r['oak'][1][1], 150)
        # A region does not carry its look itself.
        self.assertNotIn('R.look', (WEB/'world'/'light_layers.js').read_text())

    def test_a_lamp_warms_the_ground_and_is_mirrored_only_in_water_below_it(self):
        r = self.node('''
globalThis.document={createElement:()=>new OffscreenCanvas(1,1)}
const {mirrorIn}=await import(%s)
const rows=['....','....','~~..','~~..','~~..','....']
console.log(JSON.stringify([mirrorIn(rows,{x:12,y:20,r:40}),mirrorIn(rows,{x:60,y:20,r:40}),mirrorIn(rows,{x:12,y:125,r:40})]))''' % json.dumps((WEB/'world/light_layers.js').as_uri()))
        lie, dry, below = r
        self.assertTrue(lie['x'] == 12 and 48 <= lie['y'] < 72 and lie['y']+lie['h'] <= 120, lie)
        self.assertIsNone(dry)
        self.assertIsNone(below)


if __name__ == '__main__':
    unittest.main()
