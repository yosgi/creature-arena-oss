"""How the browser draws easter eggs (web/world/eggs.js) and pages the journal page of them."""
import json
import re
import subprocess
import unittest
from pathlib import Path

WEB = Path(__file__).resolve().parents[1] / 'web'


def node(script):
    code = 'globalThis.document={documentElement:{lang:"zh"}};const E=await import(%s);%s' % (
        json.dumps((WEB / 'world/eggs.js').as_uri()), script)
    out = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


class View(unittest.TestCase):
    def test_a_partner_steps_beside_its_trainer_and_looks(self):
        got = node('''
          const rows=Array(20).fill('.'.repeat(20)), s={scene:{trip:{eggs:{hint:[[300,100,'x'],null]}}},players:[{moving:false}]}
          const start={pos:[100,170],moving:false,face:0,walkPhase:0,idlePhase:0}
          let f=start; for(let i=0;i<60;i++)f=E.notice(s,0,f,[100,150],null,rows,.03)
          const away=E.notice({...s,players:[{moving:true}]},0,start,[100,150],null,rows,.03)
          let g=start; for(let i=0;i<60;i++)g=E.notice(s,0,g,[100,150],[124,150],rows,.03)
          console.log(JSON.stringify([f.pos.map(Math.round),f.moving,f.face,g.pos[0]<100,away===start]))''')
        pos, moving, face, other_side, unchanged = got
        self.assertEqual([[125, 153], False], [pos, moving])
        self.assertIn(face, (5, 6))  # 5 is north-east, 6 east
        self.assertTrue(other_side, 'the friend stands there')
        self.assertTrue(unchanged, 'nothing while walking')

    def test_the_follower_glides_and_stays_attached(self):
        got = node('''
          let f=null; const act={at:[200,100],face:6,walk:1}
          f=E.lead({pos:[150,100],walkPhase:0,idlePhase:0},act,[100,100],.05)
          const first=f.pos[0]; for(let i=0;i<80;i++)f=E.lead(f,act,[100,100],.05)
          console.log(JSON.stringify([first>150&&first<200,Math.round(f.pos[0]),f.trail,Math.round(f.length)]))''')
        self.assertEqual([True, 200, [[100, 100]], 100], got)

    def test_sprites_are_loaded_before_the_scene(self):
        got = node('''console.log(JSON.stringify([E.forms(null,null),E.forms({eggs:{found:[],hint:[[1,2,'a'],null],ball:[null,['a','pichu',false]],
          scene:{cast:{x:{form:'mareep'},y:{look:3}}}}},{eggs:{a:{forms:['growlithe']}}})]))''')
        self.assertEqual([[], ['pichu', 'mareep', 'growlithe']], got)

    def test_sounds_play_once_and_only_on_one_page(self):
        got = node('''
          const heard=[], s=(id)=>({scene:{trip:{eggs:{scene:{id:1,sounds:id?[[id,'confirm']]:[]}}}}}), beep=c=>heard.push(c)
          E.sounds(s(0),0,beep,false);E.sounds(s(2),0,beep,false);E.sounds(s(2),0,beep,false);E.sounds(s(3),1,beep,true)
          console.log(JSON.stringify(heard))''')
        self.assertEqual(['confirm'], got)

    def test_poses_of_the_server_are_known(self):
        from stories.eggs import POSES
        source = (WEB / 'world/eggs.js').read_text(encoding='utf-8')
        for pose in POSES:
            self.assertRegex(source, r"=== '%s'" % pose)

    def test_the_journal_shows_no_total(self):
        page = (WEB / 'field/egg_page.js').read_text(encoding='utf-8')
        self.assertIsNone(re.search(r"tr\(", page))
        self.assertIn('.eggWall', (WEB / 'popup.js').read_text(encoding='utf-8'))


if __name__ == '__main__':
    unittest.main()
