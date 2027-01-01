"""The bar above a battle (web/field/battle_bar.js): when it can be left, and by pressing again."""
import json
import subprocess
import unittest
from pathlib import Path

from transport.static_data import INFO

WEB = Path(__file__).resolve().parents[1]/'web'
SETUP = """
let now=5000; const later=[]; performance.now=()=>now
globalThis.setTimeout=(f,ms)=>later.push([now+ms,f])
const pass=ms=>{now+=ms;for(const [at,f] of later.splice(0))at<=now?f():later.push([at,f])}
// Just enough of a page: elements by id, made from the ids in the HTML that is written.
const found={}
const write=(html,off)=>{ if(off) for(const id of off)delete found[id]
  for(const [tag,id] of html.matchAll(/<\\w+ id="(\\w+)"[^>]*>/g))found[id]={dataset:{},classList:{toggle(){}},textContent:'',html:tag}
  if(found.encounterBar)found.encounterBar.lastElementChild={set outerHTML(v){write(v,['retreat'])}} }
globalThis.document={documentElement:{lang:'zh',dataset:{},hasAttribute:()=>false,classList:{contains:()=>false}},getElementById:id=>found[id]||null,createElement:()=>({style:{},getContext:()=>({})}),querySelector:()=>null,addEventListener(){}}
globalThis.addEventListener=()=>{}; globalThis.matchMedia=()=>({matches:false,addEventListener(){}}); globalThis.localStorage={getItem:()=>null,setItem(){}}
const url=%s, W=await import(url+'world.js'), B=await import(url+'field/battle_bar.js')
W.initWorld(JSON.parse(%s),{})
const sent=[], ui={insertAdjacentHTML:(_,html)=>write(html,Object.keys(found))}
const gym=more=>({trial:'道馆',...more})
const out=v=>{process.stdout.write(JSON.stringify(v));process.exit(0)}
"""


def node(body):
    script = SETUP % (json.dumps(WEB.as_uri()+'/'), json.dumps(json.dumps(INFO['info.json'])))+body
    # Through standard input: Linux allows only 128 KB for one argument.
    got = subprocess.run(['node', '--input-type=module', '-'], input=script, capture_output=True, text=True, timeout=60)
    if got.returncode or got.stderr:
        raise AssertionError(got.stderr[-2000:])
    return json.loads(got.stdout)


class Opening(unittest.TestCase):
    def test_the_opening_bar_keeps_its_button_on_one_line_also_beside_a_wide_battle(self):
        """In landscape the bar of the battle wraps; at 54 pixels its second line stood below the frame."""
        import re
        css = re.sub(r'/\*.*?\*/', '', (WEB/'css/battle.css').read_text('utf-8'), flags=re.S)
        rules = dict((s.strip(), b) for s, b in re.findall(r'([^{}]+)\{([^{}]*)\}', css))
        over = '#game:has(.battleIntro:not([data-opening])) #encounterBar'
        self.assertIn('flex-wrap:wrap', rules['body[data-battle=side] #encounterBar'])
        self.assertIn('flex-wrap:nowrap', rules[over])
        self.assertIn('flex:1 1 0', rules[over+' div'])
        self.assertIn('flex:none', rules[over+' button'])


class Bar(unittest.TestCase):
    def test_a_gym_can_be_left_until_it_begins(self):
        got = node("""
          const b=()=>!!document.getElementById('retreat'), seen=[]
          B.battleUI(ui,gym({canRetreat:true}),x=>sent.push(x)); seen.push(b())
          B.updateBattle(gym({canRetreat:true})); document.getElementById('retreat').onclick()
          B.updateBattle(gym({canRetreat:false})); seen.push(b()); B.updateBattle(gym({canRetreat:false})); seen.push(b())
          B.updateBattle(gym({canRetreat:true})); seen.push(b()); pass(2000); document.getElementById('retreat').onclick()
          out([seen,sent])""")
        self.assertEqual([[True, False, False, True], ['retreat', 'retreat']], got)

    def test_the_button_rests_a_moment_and_can_be_pressed_again(self):
        for trial in ('gym()', "{key:0,hp:100,level:3}"):
            got = node("""
              const a=%s, off=()=>!!document.getElementById('retreat').disabled, seen=[]
              B.battleUI(ui,a,x=>sent.push(x)); B.updateBattle(a); seen.push(off())
              document.getElementById('retreat').onclick(); seen.push(off()); B.updateBattle(a); seen.push(off())
              pass(1600); seen.push(off()); B.updateBattle(a); seen.push(off())
              document.getElementById('retreat').onclick(); B.updateBattle({...a,ending:'A'}); pass(1600); seen.push(off())
              out([seen,sent.length])""" % trial.replace('key:0', "key:'squirtle'"))
            self.assertEqual([[False, True, True, False, False, True], 2], got)


    def test_a_battle_for_two_asks_before_it_ends_for_both(self):
        for more, two in (('coop:true', True), ('duel:true', True), ('coop:false', False)):
            got = node("""
              const a=gym({%s}), b=()=>document.getElementById('retreat'), n=[], press=()=>{b().onclick();n.push(sent.length)}
              B.battleUI(ui,a,x=>sent.push(x)); B.updateBattle(a)
              press(); const says=b().textContent; press(); pass(4100); B.updateBattle(a)
              press(); pass(600); press()
              out([n,says])""" % more)
            self.assertEqual([[0, 0, 0, 1] if two else [1, 2, 3, 4], two], [got[0], '两个人' in got[1]], more)


if __name__ == '__main__':
    unittest.main()
