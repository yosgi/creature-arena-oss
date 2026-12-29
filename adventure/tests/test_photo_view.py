"""Putting a picture together and keeping it, in the browser (web/photo)."""
import json
import re
import shutil
import subprocess
import unittest
from pathlib import Path

from transport import photos

WEB = Path(__file__).resolve().parents[1] / 'web'


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class PhotoView(unittest.TestCase):
    def run_node(self, body):
        script = ("const c=await import(%s); const s=await import(%s);const out=x=>console.log(JSON.stringify(x));%s"
                  % (json.dumps((WEB / 'photo/compose.js').as_uri()), json.dumps((WEB / 'photo/store.js').as_uri()), body))
        done = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual('', done.stderr)
        return json.loads(done.stdout)

    def test_time_is_shown_in_utc_plus_8(self):
        self.assertEqual(['2026年12月24日 01:30', '2027年1月1日 07:59', ''], self.run_node(
            "out(['2026-12-23T17:30:00.000Z','2026-12-31T23:59:59.000Z','?'].map(c.stamp))"))

    def test_size_stays_within_limits(self):
        for w, h, ratio in ((1280, 800, 2), (3840, 2160, 1), (390, 844, 3), (1920, 1080, 1), (640, 320, 1)):
            s = self.run_node(f'out(c.sizes({w},{h},{ratio}))')
            self.assertAlmostEqual(w/h, s['pw']/s['ph'], delta=.02)
            self.assertLessEqual(max(s['w'], s['h']), 2100)
            self.assertGreaterEqual(s['pw'], min(w, 1900))

    def test_visible_part_of_the_arena(self):
        self.assertEqual([[0, 70, 400, 700], [10, 0, 280, 95], [0, 0, 5, 6], [0, 50, 360, 480], [0, 0, 9, 9]], self.run_node("""
          out([c.clipBox('inset(7% 0px 23% round 8px)',400,1000), c.clipBox('inset(0px 10px 5px)',300,100), c.clipBox('none',5,6),
            c.clipBox('path(evenodd, "M 0 50 H 360 V 530 H 0 Z M 5 5 H 9 Z")',360,640), c.clipBox('',9,9)])"""))

    def test_upload_is_what_the_server_reads(self):
        sent = self.run_node("""
          const b=s.pack({place:'白沙滩',names:['小北','A']},new Blob(['tt']),new Blob(['photo']))
          out([...new Uint8Array(await b.arrayBuffer())])""")
        self.assertEqual(({'place': '白沙滩', 'names': ['小北', 'A']}, b'tt', b'photo'), photos.unpack(bytes(sent)))

    def test_every_refusal_has_its_own_words(self):
        source = Path(photos.__file__).read_text('utf-8')
        codes = set(re.findall(r"PhotoError\(\d+, '(\w+)'\)", source))
        self.assertEqual({'bad', 'big', 'full', 'disk', 'missing'}, codes)
        said = self.run_node("out(['full','disk','big','bad'].map(code=>s.reason({code})))")
        self.assertEqual(4, len(set(said)))

    def test_pictures_are_put_together_in_screen_order(self):
        r = self.run_node("""
          const calls=[], ctx=new Proxy({measureText:t=>({width:t.length*10})},{get:(o,k)=>k in o?o[k]:(...a)=>{calls.push([k,...a])},set:()=>true})
          const layer=(n,o)=>({canvas:{n,width:100,height:100},x:0,y:0,w:1000,h:500,...o})
          const {arena}=c.compose({w:1000,h:500,ratio:1,layers:[layer('map'),layer('back',{cover:true}),layer('gone',{canvas:{width:0,height:0}}),layer('arena',{arena:true,x:400,w:200,clip:[0,50,200,400]})],
            talks:[{x:0,y:0,w:1000,h:500,speaker:'阿南',text:'你好'}],split:true,place:'白沙滩',names:['小北','阿南'],at:0},(width,height)=>({width,height,getContext:()=>ctx}))
          out({order:calls.filter(x=>x[0]==='drawImage').map(x=>[x[1].n,...x.slice(2)]), text:calls.filter(x=>x[0]==='fillText').map(x=>x[1]), arena})""")
        self.assertEqual([['map', 0, 0, 100, 100, 0, 0, 1000, 500], ['back', 0, 25, 100, 50, 0, 0, 1000, 500],
                          ['arena', 0, 10, 100, 80, 400, 50, 200, 400]], r['order'])
        self.assertEqual(['阿南', '你好', '1970年1月1日 08:00', '白沙滩', '小北 & 阿南'], r['text'])
        self.assertEqual([200, 400], r['arena'][2:])


class ButtonInASharedBattle(unittest.TestCase):
    """With one arena for both, the hands grow upward from the bottom: the button stays above them."""
    # Measured in the browser: right end of the "split" box in English, and the top of the tallest hand (choosing
    # whom to send in) with the bottom of the bar above it.
    SPLIT_RIGHT = 202
    NORMAL = {(1280, 720): (64, 262), (1440, 900): (64, 442), (1920, 1080): (64, 622)}
    LARGEST = {(1440, 900): (103, 305), (1920, 1080): (83, 485)}

    def test_it_stands_between_the_bar_and_the_hand(self):
        css = (WEB / 'css/photo.css').read_text('utf-8')
        rule = re.search(r'\nbody\.shared-battle #photoButton \{ top:(\d+)px; left:calc\(var\(--seatWidth\) - (\d+)px\); transform:none \}', css)
        self.assertTrue(rule, 'the button has no place of its own in a shared battle')
        normal, back = map(int, rule.groups())
        large = int(re.search(r'\nhtml\.big-battle body\.shared-battle #photoButton \{ top:(\d+)px \}', css)[1])
        low = int(re.search(r'max-height:(\d+)px\) \{ html\.big-battle body\.shared-battle #photoButton \{ visibility:hidden', css)[1])
        self.assertTrue(720 <= low < 900)
        self.assertIn('--arenaWidth: min(50vw, calc((100dvh - 16px) * 720 / 878))', (WEB / 'couch.html').read_text('utf-8'))
        for top, places in ((normal, self.NORMAL), (large, self.LARGEST)):
            for (w, h), (bar, hand) in places.items():
                for size in (42, 46):  # mouse, finger
                    with self.subTest(window=(w, h), size=size, top=top):
                        seat = (w - min(w / 2, (h - 16) * 720 / 878)) / 2
                        self.assertGreater(seat - back, self.SPLIT_RIGHT)
                        self.assertLess(seat - back + size, seat)
                        self.assertGreater(top, bar)
                        self.assertLess(top + size, hand)

    def test_no_later_rule_moves_it_back(self):
        sizes = (WEB / 'css/ui_size.css').read_text('utf-8')
        for selector, body in re.findall(r'([^{}]*#photoButton[^{}]*)\{([^}]*)\}', sizes):
            if 'shared-battle' in selector:
                self.assertNotIn('top', body)


class InABattle(unittest.TestCase):
    """While somebody fights, neither the button nor the picture that flies to it lies over the field."""
    CSS = (WEB / 'css/photo.css').read_text('utf-8')

    def test_the_page_knows_which_half_shows_a_battle(self):
        source = (WEB / 'photo/split_battle.js').as_uri()
        done = subprocess.run(['node', '--input-type=module', '-e', """
          const { splitBattle } = await import(%s), at=(fight,shape='')=>({fight,shape})
          console.log(JSON.stringify([
            splitBattle('fixed',at(true,'stack'),at(false),false), splitBattle('fixed',at(true,'stack'),at(false),true),
            splitBattle('fixed',at(true),at(true,'stack'),false), splitBattle('fixed',at(false),at(false),false),
            splitBattle('shared-battle',at(true,'stack'),at(true,'stack'),false), splitBattle('fixed',null,at(true,'stack'),false)]))""" % json.dumps(source)],
            capture_output=True, text=True, timeout=30)
        self.assertEqual('', done.stderr)
        self.assertEqual(['stack', 'right', 'other', '', '', 'right'], json.loads(done.stdout))

    def test_the_button_leaves_the_field_of_the_left_half(self):
        self.assertRegex(self.CSS, r'body\[data-split-battle=other\] #photoButton \{ visibility:hidden \}')
        self.assertRegex(self.CSS, r'body\[data-split-battle=stack\] #photoButton \{ left:calc\(50% - \d+px\); top:auto; bottom:\d+px; transform:none \}')

    def test_the_picture_is_small_and_at_the_side(self):
        for place in ('body.shared-battle', 'body[data-split-battle=stack]', 'body[data-split-battle=other]', 'body[data-split-battle=right]',
                      '#game.combat >', 'body[data-battle=side] #game.combat >', 'body[data-battle=stack] #game.combat >'):
            with self.subTest(place):
                rule = re.search(re.escape(place) + r' \.photoFly \{([^}]*)\}', self.CSS)
                self.assertTrue(rule, 'the picture lies over the middle')
                self.assertLessEqual(int(re.search(r'width:(?:min\([^;]*, ?)?(\d+)px', rule[1])[1]), 200)
                self.assertIn('margin:0', rule[1])
                self.assertNotIn('50%', rule[1].replace('left:calc(50% - ', ''))


if __name__ == '__main__':
    unittest.main()
