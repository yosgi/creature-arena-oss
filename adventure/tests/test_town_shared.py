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
from i18n.catalog import translate
from transport.resources import FILES

WEB = Path(__file__).parents[1]/'web'


def js(body):
    code = ''.join("import {%s} from '%s'\n" % (names, (WEB/f).as_uri()) for names, f in
                   (('samePlay', 'town_shared.js'), ('lifted', 'town_games.js'), ('actionKey,buttonFace,sayKeys,inputState,sample,readPad', 'pad.js')))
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
                            "['a','b','x','y'].map(k=>actionKey(k,2,true)),['a','b','x','y'].map(k=>actionKey(k,0,false)),]"),
                         [list('FGRT'), list('KLIO'), list('ABXY'), ['E', 'Esc', 'F', 'Y']])

    def test_left_and_right_name_the_keys_of_each_device(self):
        self.assertEqual(js("[[0,false],[1,false],[2,false],[1,true],[2,true]].map(([s,p])=>['left','right'].map(k=>actionKey(k,s,p)))"),
                         [['A', 'D'], ['A', 'D'], ['←', '→'], ['◀', '▶'], ['◀', '▶']])
        self.assertEqual(js("[buttonFace('left','◀',2,false),buttonFace('left','◀',1,false),buttonFace('left','左鼓',2,true)]"),
                         [['←', ''], ['A', '◀'], ['◀', '左鼓']])

    def test_the_named_side_keys_are_the_ones_the_seats_walk_with(self):
        couch = (WEB/'couch.js').read_text()
        pairs = re.findall(r"left: '(\w+)', right: '(\w+)'", couch)
        self.assertEqual([('KeyA', 'KeyD'), ('ArrowLeft', 'ArrowRight')], pairs)

    def test_left_is_always_the_left_button(self):
        class Field:
            now, solo, players = 0, False, [{'lead': 'charmander'}]
            def town_friend(self, i): return None
        for kind in ('drums', 'sort', 'contest', 'photo', 'ferris'):
            play = town_games.GAMES[kind](Field(), 0, 1)
            keys = [k for k, _ in play.bar(0)]
            self.assertEqual(('left', 'right'), (keys[0], keys[-1]), kind)

    def test_the_worker_can_paint_every_picture_a_game_asks_for(self):
        source = (WEB/'town_games.js').read_text()
        asked = set(re.findall(r"\['(props|scenes)','(\w+)'", source))
        used = set(re.findall(r"\b(props|scenes)\.(\w+)\(", source))
        self.assertGreater(len(asked), 25)
        # Light is a canvas gradient, made on the page. The others are painted on first use.
        by_page = {('scenes', 'beam'), ('scenes', 'halo'), ('props', 'lampGlow'), ('props', 'salute')}
        self.assertEqual(set(), used-asked-by_page)
        script = f"""
          import * as props from {json.dumps((WEB/'town_props.js').as_uri())}
          import * as scenes from {json.dumps((WEB/'town_scenes.js').as_uri())}
          const modules = {{props, scenes}}, args = {{bowl: ['back'], scanner: ['back'], prize: ['cup'], hat: ['bow'], place: ['mill'], paper: [112, 140], parlour: ['art', '#e6cf9f'], skyView: ['day']}}
          console.log(JSON.stringify({json.dumps(sorted(asked))}.filter(([from, name]) => {{
            const {{image, ox, oy}} = modules[from][name](...(args[name] || [0, 1, 1]))
            return !(image.data.length === image.width * image.height * 4 && image.data.some(v => v) && Number.isFinite(ox + oy))
          }})))"""
        out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, check=True)
        self.assertEqual([], json.loads(out.stdout))

    def test_words_over_the_view_of_the_wheel_never_meet(self):
        words = [['Shipwreck Bay', 206, 62, 10, 0, True], ['North Wind Mountain', 269, 58, 10, 1, True],
                 ['Hm?', 215, 60, 11, 0], ['再高一点……', 60, 60, 11, 1], ['Lighthouse', 2, 90, 10, 0], ['Too far right', 9999, 90, 10, 0]]
        put = js('lifted(%s,(s,size)=>s.length*size*.55)' % json.dumps(words))
        self.assertEqual([words[0][:4], words[3][:4]], [put[0][:4], put[3][:4]])  # nothing in the way: it stays
        self.assertGreater(put[4][1], 25)  # nothing is cut at the sides
        self.assertLess(put[5][1], 400)
        boxes = [(x-len(s)*size*.275, x+len(s)*size*.275, y-size, y)
                 for s, x, y, size, *_ in put]
        for n, a in enumerate(boxes):
            for b in boxes[:n]:
                self.assertTrue(a[1] <= b[0] or b[1] <= a[0] or a[3] <= b[2] or b[3] <= a[2], (a, b))

    def test_every_push_counts_once_on_keys_and_stick(self):
        run = "(()=>{const s=inputState();return %s.map((r,n)=>{const p=sample(s,r,n*200);return [p.press.left,p.press.right].map(Number).join('')})})()"
        key = "((l,r)=>({x:r-l,y:0,held:{left:!!l,right:!!r}}))"
        # The right key goes down before the left one is up; holding never repeats.
        self.assertEqual(js(run % ("[[0,0],[1,0],[1,1],[0,1],[0,1],[0,0],[0,1]].map(a=>%s(...a))" % key)),
                         ['00', '10', '01', '00', '00', '00', '01'])
        stick = "(x=>readPad({axes:[x,0],buttons:[]}))"
        # A stick trembling around the threshold is one push.
        self.assertEqual(js(run % ("[0,-.6,-.5,-.6,-.1,-.9,.9].map(%s)" % stick)),
                         ['00', '10', '00', '00', '00', '10', '01'])

    def test_the_how_to_line_names_real_keys_in_every_game(self):
        lines = [g.how for g in town_games.GAMES.values() if g.how]
        said = js("%s.map(s=>sayKeys(s,k=>'['+k+']'))" % json.dumps(lines))
        for line, out in zip(lines, said):
            self.assertIsNone(re.search(r'(?<![A-Za-z\[])[ABXY](?![A-Za-z\]])', out), out)
            self.assertEqual(out.replace('[a]', 'A').replace('[b]', 'B').replace('[x]', 'X').replace('[y]', 'Y'), line)

    def test_an_english_article_is_no_key(self):
        said = js("['A paper net tears. X switches.','Scoop with A. A net tears!','Look, press A to call. (A bell rings.)','A','A 下网'].map(s=>sayKeys(s,k=>'['+k+']'))")
        self.assertEqual(['A paper net tears. [x] switches.', 'Scoop with [a]. A net tears!', 'Look, press [a] to call. (A bell rings.)', '[a]', '[a] 下网'], said)

    def test_english_instructions_name_the_same_keys_as_the_chinese(self):
        lines = [g.how for g in town_games.GAMES.values() if g.how]
        there = [translate(line, 'en') for line in lines]
        self.assertFalse(set(lines) & set(there), 'every one is translated')
        keys = [[sorted(re.findall(r'\[([abxy])\]', out)) for out in js("%s.map(s=>sayKeys(s,k=>'['+k+']'))" % json.dumps(rows))] for rows in (lines, there)]
        for line, ours, theirs in zip(there, *keys):
            self.assertEqual(ours, theirs, line)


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
