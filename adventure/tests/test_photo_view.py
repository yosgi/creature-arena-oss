"""Putting a picture together and keeping it, in the browser (web/photo)."""
import json
import re
import shutil
import struct
import subprocess
import unittest
from pathlib import Path

from transport import photos

WEB = Path(__file__).resolve().parents[1] / 'web'


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class PhotoView(unittest.TestCase):
    def run_node(self, body):
        script = ("const c=await import(%s); const s=await import(%s);const out=x=>console.log(JSON.stringify(x));%s"
                  % (json.dumps((WEB / 'photo/compose.js').as_uri()), json.dumps((WEB / 'photo/store.js').as_uri()), body))
        done = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual('', done.stderr)
        return json.loads(done.stdout)

    def test_time_is_shown_in_utc_plus_8(self):
        self.assertEqual(['2026年12月24日 01:30', '2027年1月1日 07:59', ''], self.run_node(
            "out(['2026-12-23T17:30:00.000Z','2026-12-31T23:59:59.000Z','?'].map(c.stamp))"))

    def test_size_stays_within_limits(self):
        for w, h, ratio in ((1280, 800, 2), (3840, 2160, 1), (390, 844, 3), (1920, 1080, 1), (640, 320, 1)):
            s = self.run_node(f'out(c.sizes({w},{h},{ratio}))')
            self.assertAlmostEqual(w/h, s['pw']/s['ph'], delta=.02)
            self.assertLessEqual(max(s['w'], s['h']), 2100)
            self.assertGreaterEqual(s['pw'], min(w, 1900))

    def test_the_small_picture_fits_the_album_of_the_server(self):
        """A phone held upright could keep no picture: the small one was higher than the server takes."""
        # A phone upright and on its side, a computer, and one half of a narrow window.
        for w, h, ratio in ((390, 844, 3), (844, 390, 3), (1280, 720, 1), (320, 900, 1)):
            with self.subTest((w, h)):
                full, small = self.run_node(f'const a=c.sizes({w},{h},{ratio});out([a,c.thumbSize(a.w,a.h)])')
                self.assertAlmostEqual(full['w']/full['h'], small['w']/small['h'], delta=.01)
                self.assertGreaterEqual(max(small['w'], small['h']), 320)
                jpeg = (b'\xff\xd8\xff\xc0'+struct.pack('>HBHHB', 11, 8, small['h'], small['w'], 1)+b'\1\x11\0\xff\xda\0\2data\xff\xd9')
                self.assertEqual((small['w'], small['h']), photos.check_picture(jpeg, photos.MAX_THUMB, 640))
        # Both ways of making it ask for this size, and the album shows all of it.
        self.assertEqual(2, (WEB / 'photo/camera.js').read_text('utf-8').count('thumbSize(')) # the worker and older browsers
        self.assertNotIn('320', (WEB / 'photo/encode_worker.js').read_text('utf-8'))
        self.assertRegex((WEB / 'css/photo.css').read_text('utf-8'), r'\.albumGrid :is\(img,canvas\) \{[^}]*object-fit:contain')

    def test_upload_is_what_the_server_reads(self):
        sent = self.run_node("""
          const b=s.pack({place:'白沙滩',names:['小北','A']},new Blob(['tt']),new Blob(['photo']))
          out([...new Uint8Array(await b.arrayBuffer())])""")
        self.assertEqual(({'place': '白沙滩', 'names': ['小北', 'A']}, b'tt', b'photo'), photos.unpack(bytes(sent)))

    def test_every_refusal_has_its_own_words(self):
        source = Path(photos.__file__).read_text('utf-8')
        codes = set(re.findall(r"PhotoError\(\d+, '(\w+)'\)", source))
        self.assertEqual({'bad', 'big', 'full', 'disk', 'missing'}, codes)
        said = self.run_node("out(['full','disk','big','bad'].map(code=>s.reason({code})))")
        self.assertEqual(4, len(set(said)))

    def test_pictures_are_put_together_in_screen_order(self):
        r = self.run_node("""
          const calls=[], ctx=new Proxy({measureText:t=>({width:t.length*10})},{get:(o,k)=>k in o?o[k]:(...a)=>{calls.push([k,...a])},set:()=>true})
          const layer=(n,o)=>({canvas:{n,width:100,height:100},x:0,y:0,w:1000,h:500,...o})
          c.compose({w:1000,h:500,ratio:1,layers:[layer('map'),layer('gone',{canvas:{width:0,height:0}}),layer('game',{x:400,w:200})],
            talks:[{x:0,y:0,w:1000,h:500,speaker:'阿南',text:'你好'}],split:true,place:'白沙滩',names:['小北','阿南'],at:0},(width,height)=>({width,height,getContext:()=>ctx}))
          out({order:calls.filter(x=>x[0]==='drawImage').map(x=>[x[1].n,...x.slice(2)]), text:calls.filter(x=>x[0]==='fillText').map(x=>x[1])})""")
        self.assertEqual([['map', 0, 0, 1000, 500], ['game', 400, 0, 200, 500]], r['order'])
        self.assertEqual(['阿南', '你好', '1970年1月1日 08:00', '白沙滩', '小北 & 阿南'], r['text'])


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class NotInABattle(unittest.TestCase):
    """The player asked for it on 2026-12-30: there are no pictures of a battle, from its opening to its result. Until then the
    camera worked there too, and tests held its button to a free place beside the field."""
    STEPS = [('field', False), ('wildFight', False), ('wildFight', True), ('wildResult', False), ('field', False)]
    FREE = [True, False, False, False, True]

    def node(self, body):
        done = subprocess.run(['node', '--input-type=module', '-e', body], capture_output=True, text=True, timeout=30)
        self.assertEqual('', done.stderr)
        return json.loads(done.stdout)

    def rule(self):
        """The two lines of game/photo.js that decide it, run on their own."""
        source = (WEB / 'game/photo.js').read_text('utf-8')
        return '\n'.join(re.sub('^export ', '', line) for line in source.splitlines()
                         if line.startswith(('export const inBattle', 'export const photoReady')))

    CAMERA = """
      const el=()=>({classList:{toggle(){}},lastChild:{textContent:''},setAttribute(){},addEventListener(){},append(){},hidden:false})
      const made=[]
      Object.assign(globalThis,{innerWidth:1280,innerHeight:720,devicePixelRatio:1,setInterval:()=>0,setTimeout:()=>0,requestAnimationFrame:()=>0,
        document:{createElement:()=>{const e=el();made.push(e);return e},documentElement:{},body:{append(){},className:'fixed',dataset:{}},getElementById:()=>null,querySelector:()=>null,querySelectorAll:()=>[]}})
      const looked=[], ws=1, pause={hidden:true}, ceremony={active:()=>false}
    """

    def test_alone(self):
        shown = self.node(self.CAMERA+"""
          let state
          %s
          const { createCamera } = await import(%s)
          const camera=createCamera({parent:document.body,ready:photoReady,look:()=>{looked.push(1);return null},sound(){},keys:()=>'P'}), out=[]
          for(const [kind,fight] of %s){
            state={scene:{kind},fight:fight?{id:1}:null}
            camera.refresh()
            const before=looked.length
            performance.now=()=>1e6*(out.length+1)
            await camera.take()
            out.push([!camera.button.hidden,looked.length>before])
          }
          console.log(JSON.stringify(out))""" % (self.rule(), json.dumps((WEB / 'photo/camera.js').as_uri()), json.dumps(self.STEPS)))
        self.assertEqual([[free, free] for free in self.FREE], shown)

    def test_two_on_one_screen(self):
        """Both fight: nothing. Only one of them: the other one still photographs the map, and nothing else is in it."""
        shown = self.node(self.CAMERA+"""
          const { createCouchCamera } = await import(%s), steps=%s, kinds=[0,0]
          %s
          const page=i=>{ const state={scene:{kind:steps[kinds[i]][0]},fight:steps[kinds[i]][1]?{}:null}; return RULE(state) }
          const doc=i=>({documentElement:{dataset:{side:i?'right':'left'},hasAttribute:()=>false},body:{dataset:{}},defaultView:{getComputedStyle:()=>({visibility:'visible',opacity:1})},getElementById:()=>null,querySelector:()=>null,
            querySelectorAll:()=>[{id:'world',getBoundingClientRect:()=>({left:0,top:0,width:640,height:720}),width:640,height:720,seat:i}]})
          const frames=[0,1].map(i=>({contentDocument:doc(i),contentWindow:{},getBoundingClientRect:()=>({left:i*640,top:0,width:640,height:720})}))
          const drawn=[], ctx=new Proxy({measureText:()=>({width:9})},{get:(o,k)=>k in o?o[k]:(...a)=>{if(k==='drawImage')drawn.push(a[0].seat)},set:()=>true})
          const canvas=()=>({width:0,height:0,getContext:()=>ctx,toBlob:done=>done(null)})
          document.createElement=n=>n==='canvas'?canvas():Object.assign(el(),{animate:()=>({finished:Promise.resolve()}),remove(){}})
          console.error=()=>{}; globalThis.requestAnimationFrame=()=>0; globalThis.clearTimeout=()=>0
          let tick; globalThis.setInterval=f=>{tick=f}
          const label=()=>{tick();return camera.button.lastChild.textContent}
          const camera=createCouchCamera({frames,api:i=>({photo:()=>page(i)?{me:i,place:'P'+i,names:[]}:null,inBattle:()=>[1,2,3].includes(kinds[i])}),sound(){}}), out=[]
          for(const a of steps.keys()) for(const b of steps.keys()){
            kinds[0]=a;kinds[1]=b;drawn.length=0
            camera.refresh()
            performance.now=()=>1e6*(out.length+1)
            await camera.take()
            out.push([!camera.button.hidden,[...new Set(drawn.filter(n=>n!==undefined))],label()])
          }
          console.log(JSON.stringify(out))""" % (json.dumps((WEB / 'photo/couch_camera.js').as_uri()), json.dumps(self.STEPS),
                                                 'const RULE=state=>{'+self.rule()+'\nreturn photoReady()}'))
        want = [[a or b, [i for i, free in enumerate((a, b)) if free], ' · '.join(key for key, free in (('1', a), ('0', b)) if free)] for a in self.FREE for b in self.FREE]
        self.assertEqual(want, shown)

    def test_a_battle_that_begins_shows_nothing_of_the_picture_before(self):
        """The picture flew over the opening of the battle, and "saved" stood there. It is saved all the same."""
        source = (WEB / 'photo/camera.js').read_text('utf-8')
        body = source[source.index('export function createCamera'):].replace('export ', '', 1)
        for how in ('never', 'one more', 'before the picture is ready', 'while it flies', 'while it says so', 'only the friend'):
            with self.subTest(how):
                got = self.node(self.CAMERA+"""
                  const how=%s, there=new Set(), saved=[], flights=[], AGAIN=600, ICON='', tr=s=>s, still=()=>false, reason=String, offscreen=()=>false
                  const page=()=>{ const e={...el(),remove(){there.delete(e)},animate:()=>({finished:new Promise(done=>flights.push(done))}),getBoundingClientRect:()=>({left:0,top:0,width:9,height:9}),getContext:()=>({drawImage(){}})}; return e }
                  const plain=page, compose=page
                  document.createElement=page
                  const parent={append:(...a)=>a.forEach(e=>there.add(e))}
                  let on=true, painted, save
                  globalThis.requestAnimationFrame=f=>{painted=f}; globalThis.clearTimeout=()=>0
                  const encodeHere=async()=>{ await null; painted(); if(how==='before the picture is ready') begins(); return {small:page(),thumb:1,photo:1} }
                  const store=async()=>({save:async()=>{ if(how==='while it flies') begins(); saved.push(1) }})
                  %s
                  const camera=createCamera({parent,ready:()=>on,look:()=>({place:'',names:[]}),sound(){},keys:()=>'P'})
                  const begins=()=>{ if(how==='only the friend') camera.clear(); else { on=false; camera.refresh() } }
                  performance.now=()=>1e6
                  const look=()=>[saved.length,[...there].filter(e=>/photoFl/.test(e.className)).length,![...there].find(e=>e.id==='photoNote').hidden]
                  const land=async()=>{ flights.splice(0).forEach(done=>done()); for(let n=0;n<9;n++) await null }
                  await camera.take()
                  const flies=look()
                  if(how==='only the friend') begins()
                  await land()
                  const out=[flies,look()]
                  if(how==='while it says so') { begins(); out.push(look()) }
                  if(how==='one more') { performance.now=()=>2e6; await camera.take(); out.push(look()); await land(); out.push(look()) }
                  console.log(JSON.stringify(out))""" % (json.dumps(how), body))
                # The picture lies over the place of the note while it flies: the note waits until it has landed.
                flies, reads, gone = [1, 2, False], [1, 0, True], [1, 0, False]
                self.assertEqual({'never': [flies, reads], 'one more': [flies, reads, [2, 2, False], [2, 0, True]], 'only the friend': [flies, gone],
                                  'while it says so': [flies, reads, gone]}.get(how, [gone, gone]), got)

    def test_a_picture_that_could_not_be_kept_is_always_said(self):
        """The next one was kept, and "saved" took the place of it; or a battle began, and it was never said."""
        source = (WEB / 'photo/camera.js').read_text('utf-8')
        body = source[source.index('export function createCamera'):].replace('export ', '', 1)
        got = self.node(self.CAMERA+"""
          const there=new Set(), AGAIN=600, ICON='', tr=s=>s, still=()=>false, reason=()=>'no', offscreen=()=>false, out=[]
          let flights=[], on=true, keeps=false, time=1e6, timers=new Map(), id=0, during=()=>{}
          const page=()=>{ const e={...el(),remove(){there.delete(e)},animate:()=>({finished:new Promise(done=>flights.push(done))}),getBoundingClientRect:()=>({left:0,top:0,width:9,height:9}),getContext:()=>({drawImage(){}})}; return e }
          const plain=page, compose=page
          document.createElement=page
          console.error=()=>{}
          globalThis.setTimeout=f=>{timers.set(++id,f);return id}; globalThis.clearTimeout=n=>timers.delete(n)
          performance.now=()=>time
          const encodeHere=async()=>({small:page(),thumb:1,photo:1})
          const store=async()=>({save:async()=>{ during(); if(!keeps) throw Error('disk') }})
          %s
          const make=()=>{ there.clear(); flights=[]; timers.clear(); on=true; during=()=>{}; return createCamera({parent:{append:(...a)=>a.forEach(e=>there.add(e))},ready:()=>on,look:()=>({place:'',names:[]}),sound(){},keys:()=>'P'}) }
          const said=()=>{ const e=[...there].find(e=>e.id==='photoNote'); return e.hidden?'':e.textContent }
          const land=async()=>{ flights.splice(0).forEach(done=>done()); for(let n=0;n<9;n++) await null }
          const over=()=>{ const all=[...timers.values()]; timers.clear(); all.forEach(f=>f()) } // the note has been read
          const take=(camera,ok)=>{ time+=1e4; keeps=ok; return camera.take() }
          let camera=make()                       // the first is lost, the second kept, both still in the air
          await take(camera,false); await take(camera,true); out.push(said()); await land(); out.push(said())
          await take(camera,true); await land(); out.push(said()); over()
          await take(camera,true); await land(); out.push(said()); over(); out.push(said())
          for(const friend of [false,true]) {     // a battle begins while it is being saved: of both, or of the friend alone
            camera=make()
            during=()=>{ if(friend) camera.clear(); else { on=false; camera.refresh() } }
            await take(camera,false); await land(); out.push(friend||said())
            on=true; camera.refresh(); out.push(said()); over(); camera.refresh(); out.push(said())
          }
          camera=make()                           // it was on screen when the battle began
          await take(camera,false); await land(); on=false; camera.refresh(); out.push(said()); on=true; camera.refresh(); out.push(said())
          console.log(JSON.stringify(out))""" % body)
        kept = '存进相册了，标题页可以看。'
        self.assertEqual(['', 'no', 'no', kept, '', '', 'no', '', True, 'no', '', '', 'no'], got)

    def test_whoever_fights_takes_none_with_the_key(self):
        self.assertIn('if (p.press.back && !guard(() => api(i)?.inBattle?.())) camera.take()', (WEB / 'couch.js').read_text('utf-8'))

    def test_the_button_and_its_picture_stay_on_the_half_with_the_map(self):
        got = self.node("const {splitBattle:s}=await import(%s);console.log(JSON.stringify([s([true,false],false),s([true,false],true),s([false,true],false),s([false,true],true),s([true,true],false),s([false,false],true)]))"
                        % json.dumps((WEB / 'photo/split_battle.js').as_uri()))
        self.assertEqual(['left', 'right', 'right', 'left', 'both', ''], got)
        css = (WEB / 'css/photo.css').read_text('utf-8')
        self.assertRegex(css, r'body\[data-split-battle=left\] #photoButton \{ left:calc\(50% \+ \d+px\) \}')
        for half, middle in (('left', 75), ('right', 25)):
            self.assertIn(f'body[data-split-battle={half}] .photoFly {{ left:{middle}% }}', css)
            # Nor does the light of the shutter reach the battle: it ends at the middle on that side.
            self.assertIn(f'body[data-split-battle={half}] .photoFlash {{ {half}:50% }}', css)
        self.assertLess(css.index('.photoFlash { position:fixed; inset:0'), css.index('[data-split-battle=left] .photoFlash'))
        # The note keeps to that half as well, with large text too.
        self.assertRegex(css, r'body\[data-split-battle=left\] #photoNote \{ left:calc\(50% \+')
        self.assertIn('body:is([data-split-battle=left],[data-split-battle=right]) #photoNote { max-width:min(360px,calc((50% - 26px - 54px*var(--ui))/var(--ui))) }', css)
        for gone in ('shared-battle', '.combat', 'data-battle'):  # there is no button in a battle that needs a place
            self.assertNotIn(gone, css)

    def test_a_press_from_the_battle_takes_none_after_it(self):
        source = (WEB / 'game/controller.js').read_text('utf-8')
        lines = [line for line in source.splitlines() if line.startswith(('  if (p.press.back)', '  if (backAt && !p.held.back)'))]
        self.assertEqual(2, len(lines))
        got = self.node("""
          const out=[]
          for(const [down,up] of [[false,false],[true,false],[false,true],[true,true]]) {
            let fight=down, backAt=0, backFought=false, taken=0
            const inBattle=()=>fight, takePhoto=()=>{ if(!fight) taken++ }
            const poll=(now,p)=>{ %s
            }
            poll(1,{press:{back:true},held:{back:true}}); fight=up; poll(2,{press:{},held:{}})
            out.push(taken)
          }
          console.log(JSON.stringify(out))""" % '\n'.join(lines))
        self.assertEqual([1, 0, 0, 0], got)

    def test_the_help_of_the_pad_leaves_it_out(self):
        self.assertIn("(inBattle() ? '' : ' · ' + tr('中间左边小键 拍照'))", (WEB / 'game/controller.js').read_text('utf-8'))


if __name__ == '__main__':
    unittest.main()
