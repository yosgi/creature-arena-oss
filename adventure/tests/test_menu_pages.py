"""Field menu: one screen when it fits, otherwise whole pages; LT / RT and the described tiles."""
import json
import re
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

    def test_the_album_opens_at_the_newest_from_either_side(self):
        """Turned back to from the first tab it showed its oldest page, the eighth of eight."""
        tab = re.search(r"tr\('纪念册'\)", (WEB / 'field/guide.js').read_text(encoding='utf-8'))
        tab = re.findall(r'id="(\w+)Page"', (WEB / 'field/guide.js').read_text(encoding='utf-8')[:tab.start()])[-1]  # its name on the real page
        r = self.node(self.LIST + '''const book=(tab)=>{const r=make([60,60,60]);r.id='guideBody';const at=r.closest;r.closest=s=>s==='#guide'?{dataset:{tab}}:at(s);return r}
P.openAtEnd(true);const a=book('%s');fill(a);const first=shown(a);P.turnPopup(a,1,true);const older=shown(a)
P.openAtEnd(true);const b=book('people');fill(b);out([first,older,shown(b)])''' % tab)
        self.assertEqual([[0], [1], [2]], r)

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

class InterfaceSize(unittest.TestCase):
    def run_size(self, body, width=1440, height=810, path='/', store='{}'):
        code = f"""
globalThis.STORE={store}
globalThis.localStorage={{getItem:k=>STORE[k]??null,setItem:(k,v)=>{{STORE[k]=String(v)}}}}
globalThis.window=globalThis; globalThis.parent=globalThis
globalThis.location={{pathname:'{path}'}}; globalThis.innerWidth={width}; globalThis.innerHeight={height}
globalThis.VARS={{}}; globalThis.CLASS={{}}; globalThis.HEARD=[]
globalThis.document={{documentElement:{{style:{{setProperty:(k,v)=>VARS[k]=v,getPropertyValue:k=>String(VARS[k])}},
  classList:{{toggle:(k,v)=>CLASS[k]=v}}}}}}
globalThis.addEventListener=()=>{{}}; globalThis.dispatchEvent=e=>HEARD.push(e.type)
const m=await import({json.dumps((WEB / 'ui_size.js').as_uri())})
console.log(JSON.stringify((()=>{{{body}}})()))"""
        done = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True)
        self.assertEqual(done.returncode, 0, done.stderr)
        return json.loads(done.stdout)

    def test_steps_are_kept_and_stay_in_range(self):
        got = self.run_size("""const seen=[]
for(let i=0;i<9;i++){m.setUiSize(m.uiSize()+m.STEP);seen.push(m.uiSize())}
const top=[STORE['prologue.ui'],VARS['--ui'],VARS['--ui-page'],VARS['--ui-battle'],CLASS.sized,CLASS['big-text'],HEARD[0]]
for(let i=0;i<12;i++)m.setUiSize(m.uiSize()-m.STEP)
return [seen,top,m.uiSize(),VARS['--ui-battle']]""")
        self.assertEqual(got[0], [1.1, 1.2, 1.3, 1.4, 1.5, 1.6, 1.6, 1.6, 1.6])
        self.assertEqual(got[1], ['1.6', 1.6, 1.3, 1.25, True, True, 'resize'])
        self.assertEqual(got[2:], [.8, 1])

    def test_a_small_window_limits_the_size_but_keeps_the_choice(self):
        store = "{'prologue.ui':'1.6'}"
        self.assertEqual(self.run_size("return [m.uiSize(),m.sizeRange().max,STORE['prologue.ui']]", 390, 844, store=store), [1.2, 1.2, '1.6'])
        self.assertEqual(self.run_size('return m.uiSize()', 320, 300, store=store), 1)
        self.assertEqual(self.run_size('return m.uiSize()', 1280, 720, store=store), 1.5)

    def test_couch_shares_one_size_and_counts_half_the_window(self):
        store = "{'couch.prologue.ui':'1.6','prologue.ui':'0.8'}"
        self.assertEqual(self.run_size('return m.uiSize()', 844, 900, '/couch.html', store), 1.3)

    def test_old_tv_mode_becomes_a_size(self):
        self.assertEqual(self.run_size('return m.uiSize()', store="{'prologue.tv':'on'}"), 1.5)
        self.assertEqual(self.run_size('return m.uiSize()', store="{'prologue.tv':'auto'}"), 1)
        self.assertEqual(self.run_size('return m.uiSize()', store="{'prologue.tv':'on','prologue.ui':'x'}"), 1.5)

    def test_a_catch_without_a_choice_is_on_the_screen(self):
        # Its dialog stays closed, and closed dialogs wait off the screen (motion.css).
        rule = re.search(r'\n\.catchCard, [^{]*\{([^}]*)\}', (WEB / 'css/catch_card.css').read_text())
        self.assertIn('translate:none', rule[1])

    def test_the_large_minigame_panel_keeps_its_picture(self):
        """The width comes from couch.html, in the panel's own pixels, and its factor from ui_size.css."""
        self.assertRegex((WEB / 'css/ui_size.css').read_text(), r'\n#sharedTown, #townPlay \{[^}]*--ui:var\(--ui-play\)')
        rule = re.search(r'#sharedTown \{[^}]*width:min\((\d+)\*var\(--vw\),(\d+)px,\(100\*var\(--vh\) - (\d+)px\)\*([\d.]+)\)', (WEB / 'couch.html').read_text())
        share, most, reserve, ratio = map(float, rule.groups())
        for width, height in ((1024, 640), (1280, 720), (1440, 810), (1920, 1080)):
            shown = []
            for size in (1, 1.6):
                k = self.run_size("return VARS['--ui-play']", width, height, '/couch.html', "{'couch.prologue.ui':'%s'}" % size)
                shown.append(min(share / 100 * width, most * k, (height - reserve * k) * ratio))
            self.assertGreaterEqual(shown[1], shown[0] * .85, (width, height))

    def test_talks_with_choices_may_use_the_whole_height(self):
        """At the largest size a window allows, a share of the height would cut off the last choices."""
        text = (WEB / 'speakers.css').read_text()
        for box in ('#storyDialogue:is(.picking,.many)', '#fieldSheet[open]:has(.picking)', '#sharedTalk'):
            self.assertRegex(text, r'html\.sized ' + re.escape(box) + r'[^{}]*\{ max-height:(min|calc)\(100\*var\(--vh\) - 36px')

    def test_scaled_things_do_not_use_viewport_units(self):
        """vw and vh would keep their size while the text grows (css/ui_size.css)."""
        inside = r'#fieldSheet|#storyDialogue|dialog#album|#mateBox|#town(Play|Bar)\b|#shared(Talk|Town)\b|#reelGame|\.card\b|\.dialog\b'
        files = ['style.css', 'speakers.css', 'couch.html', *('css/' + p.name for p in sorted((WEB / 'css').glob('*.css')))]
        for name in files:
            text = re.sub(r'/\*.*?\*/', '', (WEB / name).read_text(), flags=re.S)
            for rule in re.findall(r'[^{}]*\{[^{}]*\}', text):
                chosen, body = rule.split('{', 1)
                if not re.search(inside, chosen) or '#toast' in chosen or name == 'css/ui_size.css':
                    continue
                # Where something stands is counted in the window, not in its own pixels.
                body = re.sub(r'(top|bottom|left|right|inset):[^;}]*', '', body)
                self.assertNotRegex(body, r'\d[sld]?v[hw]\b', name)


if __name__ == '__main__':
    unittest.main()
