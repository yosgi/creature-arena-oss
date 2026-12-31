"""The title page asks for the mode first: solo, two on one screen, or online with a friend. Run
with python3 -m unittest -v test_modes.py.
"""
import json
import re
import shutil
import subprocess
import unittest
from pathlib import Path

from transport.resources import FILES

WEB = Path(__file__).parents[1] / 'web'


@unittest.skipUnless(shutil.which('node'), 'node 不可用')
class ModeFunctions(unittest.TestCase):
    def run_js(self, body):
        code = "import * as m from '" + (WEB/'modes.js').as_uri() + "'\nconst out=(()=>{" + body + "})()\nconsole.log(JSON.stringify(out))"
        done = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True, timeout=30)
        self.assertEqual(done.returncode, 0, done.stderr)
        return json.loads(done.stdout)

    STORE = """
      const store={'summer.last':'SSSSSSSS','wild.saves':'SSSSSSSS,CCCCCCCC,FFFFFFFF,LLLLLLLL,QQQQQQQQ,CCCCCCCC,bad',
        'wild.mode.SSSSSSSS':'solo','wild.mode.CCCCCCCC':'friends','couch2.summer.CCCCCCCC':'k','wild.mode.FFFFFFFF':'friends','couch2.summer.LLLLLLLL':'k',
        'wild.mode.QQQQQQQQ':'constructor'}
      const read=k=>store[k]??null
    """

    def test_save_modes_including_old_saves(self):
        got = self.run_js(self.STORE + "return ['SSSSSSSS','CCCCCCCC','FFFFFFFF','LLLLLLLL','QQQQQQQQ'].map(c=>m.saveMode(c,read))")
        # A world where 2P left a key is a couch world, even if it was opened from the solo page
        # later. Others without a record are not guessed, and a broken record counts as none.
        self.assertEqual(got, ['solo', 'couch', 'friends', 'couch', ''])

    def test_couch_title_never_offers_saves_player_two_cannot_enter(self):
        got = self.run_js(self.STORE + "return [m.savesFor(false,read),m.savesFor(true,read)]")
        self.assertEqual(got[0], dict(prior='SSSSSSSS', archive=['CCCCCCCC', 'FFFFFFFF', 'LLLLLLLL', 'QQQQQQQQ']))
        self.assertEqual(got[1], dict(prior='', archive=['CCCCCCCC', 'LLLLLLLL', 'QQQQQQQQ']))
        self.assertEqual(self.run_js("return m.savesFor(false,()=>null)"), dict(prior='', archive=[]))

    def test_page_switch_keeps_display_switches_only(self):
        got = self.run_js("return [m.pageUrl('./','?core=0&resume=X&t=9'),m.pageUrl('./couch.html','?a',{resume:'CCCCCCCC'}),m.pageUrl('./','')]")
        self.assertEqual(got, ['./?core=0', './couch.html?resume=CCCCCCCC', './'])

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

    def test_couch_key_names_match_the_real_bindings(self):
        # The keys shown by pad.js must be the ones couch.js listens to, for every seat.
        script = "import {COUCH_KEYS} from %s;console.log(JSON.stringify(COUCH_KEYS))" % json.dumps((WEB/'pad.js').as_uri())
        names = json.loads(subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, check=True).stdout)
        couch = (WEB/'couch.js').read_text()
        rows = re.findall(r"\{ up: 'Key.*?\},|\{ up: 'Arrow.*?\},", couch, re.S)
        self.assertEqual(len(rows), 2)
        for seat, row in zip('12', rows):
            for name, shown in names[seat].items():
                # a keyboard has no L3, the menu is on start
                bind = {'L3': 'start'}.get(name, name.lower())
                codes = re.search(r"\b%s: (\[[^\]]+\]|'\w+')" % bind, row).group(1)
                self.assertIn({'Tab': "'Tab'", '回车': "'Enter'"}.get(shown, "'Key%s'" % shown), codes, (seat, name))


@unittest.skipUnless(shutil.which('node'), 'node 不可用')
class SoloBattleKeys(unittest.TestCase):
    def test_cards_show_the_key_that_really_plays_them(self):
        code = ("import * as p from '"+(WEB/'pad.js').as_uri()+"'\n"
                "const root=(couch,pad)=>({dataset:couch?{couch}:{},hasAttribute:k=>k==='data-gamepad'&&pad})\n"
                "const see=(couch,pad)=>{globalThis.document={documentElement:root(couch,pad)};return ['A','B','X','Y'].map(p.battleKey).join('')}\n"
                "console.log(JSON.stringify([see('',false),see('',true),see('1',false),see('2',false),p.BATTLE_KEYS]))")
        done = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True, timeout=30)
        self.assertEqual(done.returncode, 0, done.stderr)
        solo, onpad, one, two, keys = json.loads(done.stdout)
        self.assertEqual([onpad, one, two], ['ABXY', 'FGRT', 'KLIO'])
        # The key written on a card plays that card; A for switching and B for the shield stay.
        self.assertEqual([keys[k.lower()] for k in solo], ['a', 'b', 'x', 'y'])


class ModeWiring(unittest.TestCase):
    @unittest.skipUnless(shutil.which('node'), 'node 不可用')
    def test_up_and_down_on_the_title_page_miss_no_line(self):
        """The narrow buttons in the last rows are off the middle, and the pad went past them."""
        script = ("import {step} from '"+(WEB/'pad.js').as_uri()+"'\n"
                  "const home={contains:e=>e.home}\n"
                  "const el=(name,left,top,w,h,inside=true)=>({name,home:inside,closest:s=>inside&&s==='.home'?home:null,"
                  "getBoundingClientRect:()=>({left,top,right:left+w,bottom:top+h,width:w,height:h})})\n"
                  "const all=[el('friends',146,405,294,67),el('arena',146,485,294,67),el('journal',146,566,183,45),el('album',339,566,101,45),"
                  "el('saves',146,621,294,45),el('zh',220,680,58,40),el('en',286,680,80,40),el('music',1020,12,60,40,false)]\n"
                  "const go=(from,dir)=>step(all,all.find(e=>e.name===from),dir)?.name||null\n"
                  "console.log(JSON.stringify([go('friends','down'),go('arena','down'),go('journal','down'),go('album','down'),"
                  "go('saves','up'),go('album','up'),go('en','up'),go('journal','right')]))")
        done = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(['arena', 'journal', 'saves', 'saves', 'journal', 'arena', 'saves', 'album'], json.loads(done.stdout))

    def test_title_offers_all_modes(self):
        self.assertIn('/modes.js', FILES)
        game = (WEB/'game/title.js').read_text()
        for ident in ('modeSolo', 'modeCouch', 'modeFriends', 'modes'):
            self.assertIn("on('" + ident + "'", game)

    def test_solo_save_opened_in_couch_moves_to_the_single_page(self):
        game = (WEB/'game/connection.js').read_text()
        self.assertIn('if (couchSeat && data.solo) return leaveCouch()', game)
        # replace: if it stayed in the history, "back" would return to the couch page and be sent
        # on again, with no way out.
        self.assertTrue("parent.location.replace(pageUrl('./', parent.location.search) + '#' + id)" in game)
        # Only the key of 2P tells whether it is a couch world, not the page that opened it.
        client = ''.join(p.read_text() for p in [WEB/'game.js', *(WEB/'game').glob('*.js')])
        self.assertNotRegex(client, r"remember\('wild\.mode\.[^\n]*'couch'")


if __name__ == '__main__':
    unittest.main()
