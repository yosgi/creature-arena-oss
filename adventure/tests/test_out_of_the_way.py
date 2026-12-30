"""Small things of the page that were in the way of two players on one screen: the key that answers a friend,
the leader beside a creature, words under the minimap, and the picture that slid into place after a battle."""
import json
import shutil
import subprocess
import unittest
from pathlib import Path

WEB = Path(__file__).resolve().parents[1]/'web'


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class OutOfTheWay(unittest.TestCase):
    def run_node(self, body):
        done = subprocess.run(['node', '--input-type=module', '-e', 'const url=%s, I=p=>import(url+p)\n%s' % (
            json.dumps(WEB.as_uri()+'/'), body)], capture_output=True, text=True, timeout=60)
        self.assertEqual('', done.stderr)
        return json.loads(done.stdout)

    def test_what_snorlax_mumbles_stays_clear_of_the_buttons(self):
        self.assertEqual([], self.run_node("""
          const m=await I('maps/windmill_meadow_story.js'), bad=[]
          const view={x:100,y:50,w:640,h:360}, hud=[[104,54,162,105],[104,108,162,190]]
          for(const x of [170,210,260,400,700]) for(const y of [130,170,250]) for(const [w,h] of [[70,34],[120,21]]) {
            const {room:[a,b,c,d]}=m.mumbleAt({x,y},w,h,view,hud)
            if(hud.some(([p,q,u,v])=>a<u&&c>p&&b<v&&d>q) || a<view.x || c>view.x+view.w || b<view.y) bad.push([x,y,w,a,b])
          }
          console.log(JSON.stringify(bad))"""))

    def test_a_picture_that_begins_is_in_its_place_at_once(self):
        """After a battle, in another room, and where the two have just come: no sliding. While they walk it still glides."""
        r = self.run_node("""
          const f=await I('world/free_room.js'), hud=[[0,0,60,60]], at=[[30,70]], move=t=>f.shift('both',t,480,270,at,hud).map(Math.round)
          const far=f.wanted(480,270,at,hud).map(Math.round), out=[]
          let t=10
          const run=(place,people,n)=>{ for(let k=0;k<n;k++) { t+=1/60; f.draws('split',place,t); at[0]=people; var got=move(t) } return got }
          out.push(run(1,[240,200],60))         // nothing in the way
          const glides=run(1,[30,70],1); out.push(Math.hypot(...glides)<Math.hypot(...far)/2)
          run(1,[240,200],60)
          out.push(JSON.stringify(run(2,[30,70],1))===JSON.stringify(far))  // another place
          run(2,[240,200],60); t+=5
          out.push(JSON.stringify(run(2,[30,70],1))===JSON.stringify(far))  // after a battle
          run(2,[30,70],3)
          out.push(run(2,[240,200],1))          // the buttons of the page changed in that moment
          console.log(JSON.stringify(out))""")
        self.assertEqual([[0, 0], True, True, True, [0, 0]], r)

    def test_the_buttons_are_measured_again_on_another_page(self):
        for name in ('game/couch_api.js', 'field/hud_edges.js'):
            text = (WEB/name).read_text(encoding='utf-8')
            self.assertRegex(text, r'if ?\(page ?=== ?hud\w* && at ?- ?hud\w* ?< ?250', name)

    def test_the_leader_is_spoken_to_from_beside_the_creature(self):
        r = self.run_node("""
          const g=await I('gyms.js'), scene=state=>({gym:{id:'tide',stage:{state,age:9}}}), s={id:'tide',x:11,y:4}, mid=11*24+12, y=4*24
          console.log(JSON.stringify([g.leaderReach(scene('idle'),'tide'),g.leaderReach(scene('away'),'tide'),g.leaderReach({},'tide'),g.leaderReach(scene('idle'),'lamplight'),
            g.tapsLeader(scene('idle'),s,mid+30,y),g.tapsLeader(scene('idle'),s,mid+80,y),g.tapsLeader(scene('away'),s,mid+30,y)]))""")
        self.assertEqual([[66, 60], None, None, None, True, False, False], r)

    def test_the_menu_is_said_to_be_open_only_on_the_map(self):
        """It is said again while it is open, and closed when a battle begins over it."""
        self.assertEqual([['here', ['menu', True]], ['here', ['menu', True]], ['here', ['menu', False]]], self.run_node("""
          globalThis.HTMLElement=class{};globalThis.location={search:''};globalThis.localStorage={getItem:()=>null,setItem(){}}
          let open=false
          const brush=new Proxy({},{get:()=>()=>({})})
          globalThis.document={documentElement:{lang:'zh',classList:{contains:()=>false},hasAttribute:()=>false},createElement:()=>({getContext:()=>brush}),
            querySelectorAll:()=>open?[{querySelector:()=>null}]:[],querySelector:()=>null,getElementById:()=>null,addEventListener(){}}
          globalThis.window=globalThis;globalThis.addEventListener??=()=>{};globalThis.innerWidth=1280
          const C=await I('field/context.js'), M=await I('field/menu_open.js'), sent=[], on=kind=>C.setState({scene:{kind}},0)
          C.bindPage({send:(...a)=>sent.push(a)})
          on('field'); open=true; M.reportMenu(0); M.reportMenu(1000); M.reportMenu(3500)
          on('wildFight'); M.reportMenu(3600); open=false; M.reportMenu(3700)
          on('field'); for(let t=4000;t<60000;t+=16) M.reportMenu(t)
          console.log(JSON.stringify(sent)); process.exit(0)"""))

    def test_a_question_that_just_came_does_not_take_the_journal_key(self):
        text = (WEB/'field.js').read_text(encoding='utf-8')
        at = text.index('const NEW_QUESTION')
        body = text[at:text.index('\n}\n', at)+3].replace('export ', '')
        self.assertEqual([True, False, False, True, True, False], self.run_node(body+"""
          const out=[answerable(5000)]
          asks('along 3',10000); out.push(answerable(10000),answerable(10700))
          asks('along 3',10700); out.push(answerable(10850)); asks('',11000); out.push(answerable(11000))
          asks('invited 9',12000); out.push(answerable(12100))
          console.log(JSON.stringify(out))"""))

    def test_in_the_menu_a_question_shows_no_key_that_turns_the_page(self):
        """The key on "accept" turned a page of the menu. There the row says to close the menu first."""
        game = (WEB/'game/controller.js').read_text(encoding='utf-8')
        at = game.index('const next = new Map()')
        body = game[at:game.index('// What A does', at)]
        got = self.run_node("""
          const button=(id,inside)=>({id,dataset:{},closest:s=>inside && s==='dialog #requestBar'})
          const shown=inside=>{ const on=true, els={acceptTrip:button('acceptTrip',inside),declineTrip:button('declineTrip',inside),primary:button('primary')}
            const PAD_KEYS=[['A',['primary']],['B',['declineTrip']],['RT',['acceptTrip']]], padEl=id=>els[id], pad={visible:el=>!!el}
            """+body+"""
            return [...next.values()] }
          console.log(JSON.stringify([shown(false),shown(true)]))""")
        self.assertEqual([['A', 'B', 'RT'], ['A']], got)
        self.assertIn('requestHow', (WEB/'field.js').read_text(encoding='utf-8'))


if __name__ == '__main__':
    unittest.main()
