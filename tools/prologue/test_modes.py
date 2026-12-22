"""标题页先选模式（单人 / 同屏双人 / 好友联机）。Run with python3 -m unittest -v test_modes.py."""
import json
import re
import shutil
import subprocess
import unittest
from pathlib import Path

from resources import FILES

WEB = Path(__file__).parent / 'web'


@unittest.skipUnless(shutil.which('node'), 'node 不可用')
class ModeFunctions(unittest.TestCase):
    def run_js(self, body):
        code = "import * as m from '" + (WEB/'modes.js').as_uri() + "'\nconst out=(()=>{" + body + "})()\nconsole.log(JSON.stringify(out))"
        done = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True, timeout=30)
        self.assertEqual(done.returncode, 0, done.stderr)
        return json.loads(done.stdout)

    STORE = """
      const store={'summer.last':'SSSSSSSS','wild.saves':'SSSSSSSS,CCCCCCCC,FFFFFFFF,LLLLLLLL,QQQQQQQQ,CCCCCCCC,bad',
        'wild.mode.SSSSSSSS':'solo','wild.mode.CCCCCCCC':'couch','wild.mode.FFFFFFFF':'friends','couch2.summer.LLLLLLLL':'k',
        'wild.mode.QQQQQQQQ':'constructor'}
      const read=k=>store[k]??null
    """

    def test_save_modes_including_old_saves(self):
        got = self.run_js(self.STORE + "return ['SSSSSSSS','CCCCCCCC','FFFFFFFF','LLLLLLLL','QQQQQQQQ'].map(c=>m.saveMode(c,read))")
        # 旧存档没有记录：2P 留过钥匙的认作同屏，其余不猜；记录坏了当作没有。
        self.assertEqual(got, ['solo', 'couch', 'friends', 'couch', ''])

    def test_couch_title_never_offers_saves_player_two_cannot_enter(self):
        got = self.run_js(self.STORE + "return [m.savesFor(false,read),m.savesFor(true,read)]")
        self.assertEqual(got[0], dict(prior='SSSSSSSS', archive=['CCCCCCCC', 'FFFFFFFF', 'LLLLLLLL', 'QQQQQQQQ']))
        self.assertEqual(got[1], dict(prior='', archive=['CCCCCCCC', 'LLLLLLLL', 'QQQQQQQQ']))
        self.assertEqual(self.run_js("return m.savesFor(false,()=>null)"), dict(prior='', archive=[]))

    def test_labels_and_ready_lines(self):
        got = self.run_js(self.STORE + """return [m.saveLabel('SSSSSSSS',read),m.saveLabel('QQQQQQQQ',read),
          m.couchReadyLine(1,true,false,true),m.couchReadyLine(2,false,true,true),m.couchReadyLine(1,false,false,false)]""")
        self.assertEqual(got[0], '单人 · SSSSSSSS')
        self.assertEqual(got[1], 'QQQQQQQQ')
        self.assertIn('2P', got[2])
        self.assertIn('键盘 K', got[2])
        self.assertIn('1P 准备好了', got[3])
        self.assertIn('键盘 K', got[3])
        self.assertIn('正在等 2P', got[4])

    def test_confirm_keys_match_the_real_bindings(self):
        keys = self.run_js("return m.CONFIRM_KEYS")
        couch = (WEB/'couch.js').read_text()
        first, second = re.findall(r"\ba: (\[[^\]]+\]|'\w+')", couch)[:2]
        self.assertIn("'Key" + keys['1'] + "'", first)
        self.assertIn("'Key" + keys['2'] + "'", second)


class ModeWiring(unittest.TestCase):
    def test_title_offers_all_modes(self):
        self.assertIn('/modes.js', FILES)
        game = (WEB/'game.js').read_text()
        for ident in ('modeSolo', 'modeCouch', 'modeFriends', 'modes'):
            self.assertIn("on('" + ident + "'", game)

    def test_solo_save_opened_in_couch_moves_to_the_single_page(self):
        game = (WEB/'game.js').read_text()
        self.assertIn('if (couchSeat && data.solo) return leaveCouch()', game)
        self.assertIn("parent.location.assign('./#' + id)", game)


if __name__ == '__main__':
    unittest.main()
