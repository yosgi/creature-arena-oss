"""同屏双人（couch.html）的静态检查和分屏镜头的数学检查。"""
import json
import shutil
import subprocess
import unittest
from pathlib import Path

from resources import FILES

WEB = Path(__file__).parent / 'web'


class CouchFiles(unittest.TestCase):
    def test_pages_are_served(self):
        for url in ('/couch.html', '/couch.js', '/pad.js'):
            self.assertIn(url, FILES)
            self.assertTrue(FILES[url].exists(), url)

    def test_same_origin_frames_allowed(self):
        server = (Path(__file__).parent / 'server.py').read_text()
        self.assertIn("frame-ancestors 'self'", server)
        self.assertNotIn("frame-ancestors 'none'", server)

    def test_second_seat_keeps_its_own_key(self):
        game = (WEB / 'game.js').read_text()
        self.assertIn("couchSeat === 2 ? 'couch2.' : ''", game)

    def test_arena_has_pad_channel(self):
        self.assertIn('arenaPadRead', (WEB / 'battle.html').read_text())
        self.assertIn('func pad_input', (Path(__file__).parent / 'battle_client.gd').read_text())


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class SplitCamera(unittest.TestCase):
    def run_node(self, body):
        script = "const f=await import(%s);%s" % (json.dumps((WEB / 'field.js').as_uri()), body)
        out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual('', out.stderr)
        return json.loads(out.stdout)

    def test_merge_and_split(self):
        r = self.run_node("""
          const W=400,H=225
          const near=f.splitCamera([100,100],[160,100],W,H)
          const a=[100,100], b=[900,100]
          const c1=f.splitCamera(a,b,W,H), c2=f.splitCamera(b,a,W,H)
          const x1=f.splitCamera([0,0],[W/2-1e-6,0],W,H).cx, x2=f.splitCamera([0,0],[W/2+1e-6,0],W,H).cx
          console.log(JSON.stringify({near:[near.cx,near.cy,near.apart<0], p1:a[0]-c1.cx, p2:b[0]-c2.cx,
            apart:c1.apart>0, jump:Math.abs(x1-x2), vertical:f.splitCamera([0,0],[0,1000],W,H).cy}))
        """)
        self.assertEqual([130, 100, True], r['near'])      # 离得近：两边镜头都在中点，画面重合
        self.assertAlmostEqual(-100, r['p1'])               # 离远了：各自站在自己那半屏的中间
        self.assertAlmostEqual(100, r['p2'])
        self.assertTrue(r['apart'])
        self.assertLess(r['jump'], 1e-5)                    # 合并与分开之间镜头连续，不会跳
        self.assertAlmostEqual(225 / 4, r['vertical'])


if __name__ == '__main__':
    unittest.main()
