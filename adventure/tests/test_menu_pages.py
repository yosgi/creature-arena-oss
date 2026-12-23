"""Field menu: one screen when it fits, otherwise whole pages; LT / RT and the described tiles."""
import json
import subprocess
import unittest
from pathlib import Path

WEB = Path(__file__).resolve().parents[1] / 'web'

# A page 100 high. Every entry has a height; the page bar is not counted.
DOM = '''
let sheetTabs=false
class El{
  constructor(o={}){Object.assign(this,{children:[],attrs:new Set(),dataset:{},style:{},classes:new Set(),listeners:{},h:0},o);for(const c of this.children)c.parent=this}
  get classList(){const s=this.classes;return{add:c=>s.add(c),remove:c=>s.delete(c),contains:c=>s.has(c),toggle:(c,on)=>on?s.add(c):s.delete(c)}}
  toggleAttribute(k,on){on?this.attrs.add(k):this.attrs.delete(k)}
  setAttribute(k,v){this[k]=v} getAttribute(k){return this[k]??null}
  get offsetHeight(){return this.h} get clientHeight(){return 100}
  get scrollHeight(){return this.children.reduce((n,c)=>n+(c.attrs.has('data-page-hidden')?0:c.h),0)}
  get firstElementChild(){return this.children[0]} get lastElementChild(){return this.children.at(-1)}
  set innerHTML(v){this.children=[new El,new El,new El]}
  hasAttribute(k){return this.attrs.has(k)}
  after(){} remove(){}
  contains(e){return e===this||this.children.some(c=>c.contains(e))}
  matches(){return false}
  closest(s){return s==='#fieldSheet'?{querySelector:()=>sheetTabs?{}:null}:s==='dialog, .card'?{querySelector:()=>null}:null}
  querySelector(s){return s==='span'?this.children[1]:null}
  querySelectorAll(){return []}
  addEventListener(k,f){this.listeners[k]=f} removeEventListener(){}
}
globalThis.window=globalThis;globalThis.innerHeight=800
globalThis.CSS={supports:()=>true}
globalThis.HTMLDialogElement=class{close(){} showModal(){}}
globalThis.matchMedia=()=>({matches:false,addEventListener(){}})
globalThis.CustomEvent=class{constructor(type,o){this.type=type;this.detail=o?.detail}}
const pages=[];globalThis.addEventListener=()=>{};globalThis.dispatchEvent=e=>{pages.push([e.detail.index,e.detail.count])}
globalThis.getComputedStyle=()=>({zoom:'1'})
globalThis.MutationObserver=class{observe(){}}
globalThis.requestAnimationFrame=()=>0
globalThis.document={body:new El,documentElement:new El,activeElement:null,createElement:()=>new El,getElementById:()=>null,querySelector:()=>null,querySelectorAll:()=>[],addEventListener(){}}
const out=v=>console.log(JSON.stringify(v))
'''


class MenuPages(unittest.TestCase):
    maxDiff = None

    def node(self, body):
        script = DOM + 'const P=await import(%s)\n' % json.dumps((WEB / 'popup.js').as_uri()) + body
        done = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=60)
        self.assertEqual('', done.stderr)
        return json.loads(done.stdout)

    LIST = '''
const make=(heights)=>new El({id:'list',className:'list',children:heights.map(h=>new El({h}))})
const shown=r=>r.children.flatMap((c,n)=>c.attrs.has('data-page-hidden')?[]:[n])
const fill=r=>P.paginate(r,r.children.map(c=>[c]))
'''

    def test_one_screen_has_no_pages(self):
        self.assertEqual([0, 1, 2, 3], self.node(self.LIST + 'const r=make([25,25,25,25]);fill(r);out(shown(r))'))

    def test_every_page_is_filled_before_the_next(self):
        r = self.node(self.LIST + '''const r=make([40,40,40,40,40]);fill(r)
const seen=[shown(r)];while(P.turnPopup(r,1,true))seen.push(shown(r));out(seen)''')
        self.assertEqual([[0, 1], [2, 3], [4]], r)

    def test_pages_stop_at_the_ends_only_when_asked(self):
        r = self.node(self.LIST + '''const r=make([60,60,60]);fill(r)
out([P.turnPopup(r,-1,true),shown(r),P.turnPopup(r,-1),shown(r),P.turnPopup(r,1,true),shown(r)])''')
        self.assertEqual([False, [0], True, [2], False, [2]], r)

    def test_a_list_reached_backwards_opens_at_its_end(self):
        r = self.node(self.LIST + 'P.openAtEnd(true);const r=make([60,60,60]);fill(r);const a=shown(r);const s=make([60,60,60]);fill(s);const o=make([60,60]);o.className="other";fill(o);out([a,shown(s),shown(o)])')
        # the same list drawn again keeps its page, another one starts at its first
        self.assertEqual([[2], [2], [0]], r)

    def test_a_short_list_reached_backwards_does_not_change_the_next(self):
        r = self.node(self.LIST + 'P.openAtEnd(true);fill(make([10]));const s=make([60,60]);fill(s);out(shown(s))')
        self.assertEqual([0], r)


class Described(unittest.TestCase):
    def test_touch_shows_first_and_acts_second(self):
        script = DOM + '''
globalThis.location={search:'',pathname:'/',href:'http://localhost/'};globalThis.localStorage={getItem:()=>null,setItem(){}}
const S=await import(%s)
const box=new El,tile={classList:{add(){},remove(){}},closest:()=>tile,getAttribute:()=>tile.off?'true':null}
const told=[];S.described(box,'.t',()=>told.push(1))
let stopped=0;const ev=t=>({target:tile,pointerType:t,preventDefault(){},stopPropagation(){stopped++}})
const tap=t=>{box.onpointerdown(ev(t));box.listeners.click(ev(t));return [told.length,stopped]}
const r=[tap('touch'),tap('touch'),tap('mouse')];tile.off=true;r.push(tap('mouse'));out(r)
''' % json.dumps((WEB / 'shop.js').as_uri())
        done = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=60)
        self.assertEqual('', done.stderr)
        # shown only; used; used with the mouse at once; a tile that is off is never used
        self.assertEqual([[1, 1], [1, 1], [1, 1], [1, 2]], json.loads(done.stdout))


class Story(unittest.TestCase):
    def test_a_long_story_is_shown_in_parts(self):
        script = DOM + """
const F=await import(%s)
class Row{constructor(h){this.h=h;this.hidden=false}}
const story=(room,heights)=>{const rows=heights.map(h=>new Row(h)),more={h:10,hidden:true}
  const info={clientHeight:room,get scrollHeight(){return 20+[...rows,more].reduce((n,r)=>n+(r.hidden?0:r.h),0)},querySelectorAll:()=>rows,querySelector:()=>more}
  F.fitStory(info);return [rows.map(r=>!r.hidden),more.hidden]}
out([story(100,[20,20,20]),story(100,[40,40,40])])
""" % json.dumps((WEB / 'people.js').as_uri())
        done = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=60)
        self.assertEqual('', done.stderr)
        whole, parts = json.loads(done.stdout)
        self.assertEqual([[True, True, True], True], whole)
        self.assertEqual([[True, False, False], False], parts)

if __name__ == '__main__':
    unittest.main()
