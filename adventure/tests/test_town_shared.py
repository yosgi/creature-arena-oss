"""Two players on one screen in the same activity of Maple Bridge: when both share one large
panel, each with their own keys (web/town_shared.js, web/pad.js).
"""
import json
import re
import shutil
import subprocess
import unittest
from pathlib import Path

from activities import town_games
from transport.resources import FILES

WEB = Path(__file__).parents[1]/'web'


def js(body):
    code = ''.join("import {%s} from '%s'\n" % (names, (WEB/f).as_uri()) for names, f in
                   (('samePlay', 'town_shared.js'), ('actionKey,sayKeys', 'pad.js')))
    run = subprocess.run(['node', '--input-type=module', '-e', code+'console.log(JSON.stringify('+body+'))'],
                         capture_output=True, text=True, timeout=30)
    if run.returncode:
        raise AssertionError(run.stderr)
    return json.loads(run.stdout)


@unittest.skipUnless(shutil.which('node'), 'needs node')
class SharedPanel(unittest.TestCase):
    def test_only_the_same_play_in_the_same_place_is_shared(self):
        a = "{id:7,region:3}"
        self.assertEqual(js("[samePlay(%s,{id:7,region:3}),samePlay(%s,{id:8,region:3}),samePlay(%s,{id:7,region:4}),"
                            "samePlay(%s,null),samePlay(null,null)]" % (a, a, a, a)), [True, False, False, False, False])

    def test_each_seat_sees_the_keys_it_really_presses(self):
        self.assertEqual(js("[['a','b','x','y'].map(k=>actionKey(k,1,false)),['a','b','x','y'].map(k=>actionKey(k,2,false)),"
                            "['a','b','x','y'].map(k=>actionKey(k,2,true)),['a','b','x','y'].map(k=>actionKey(k,0,false)),actionKey('left',1,true)]"),
                         [list('FGRT'), list('KLIO'), list('ABXY'), ['E', 'Esc', 'F', 'Y'], ''])

    def test_the_how_to_line_names_real_keys_in_every_game(self):
        lines = [g.how for g in town_games.GAMES.values() if g.how]
        said = js("%s.map(s=>sayKeys(s,k=>'['+k+']'))" % json.dumps(lines))
        for line, out in zip(lines, said):
            self.assertIsNone(re.search(r'(?<![A-Za-z\[])[ABXY](?![A-Za-z\]])', out), out)
            self.assertEqual(out.replace('[a]', 'A').replace('[b]', 'B').replace('[x]', 'X').replace('[y]', 'Y'), line)


class Wiring(unittest.TestCase):
    def test_the_page_can_load_it(self):
        self.assertIn('/town_shared.js', FILES)
        self.assertIn('#sharedTown', (WEB/'couch.html').read_text())

    def test_leaving_takes_only_that_seat_out(self):
        class Field:
            now, solo, players = 0, False, [{'lead': 'charmander'}, {'lead': 'squirtle'}]
            def town_friend(self, i): return 1-i
        play = town_games.Koi(Field(), 0, 1)
        self.assertTrue(play.join(1))
        play.quit(1)
        self.assertEqual((play.seats, list(play.hands)), ([0], [0]))


if __name__ == '__main__':
    unittest.main()
