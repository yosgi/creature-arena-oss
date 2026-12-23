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


if __name__ == '__main__':
    unittest.main()
