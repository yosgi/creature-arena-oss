"""Whoever stands behind a tree shows through it, and never vanishes themselves."""
import json
import subprocess
import unittest
from pathlib import Path

WEB = Path(__file__).parents[1] / 'web'


class Reveal(unittest.TestCase):
    def test_the_picture_is_taken_after_the_body_is_drawn(self):
        js = f'''import {{begin}} from {json.dumps((WEB / 'world/reveal.js').as_uri())}
          const out=[]
          for(const y of [420,428.5,428.98,428.995,428.9999,428.999999]){{
            let objects
            for(let t=0;t<1;t+=.1){{const s=begin({{x:0,y:0,w:900,h:900}},t);objects=[];s.front(429,null,80,380,60,70);s.front(453,null,80,400,60,60);s.add({{}},objects,[[100,y,'a'+y]])}}
            out.push([y,...objects.map(o=>o[0])])}}
          console.log(JSON.stringify(out))'''
        run = subprocess.run(['node', '--input-type=module', '-e', js], capture_output=True, text=True, timeout=60)
        self.assertEqual(run.returncode, 0, run.stderr[-800:])
        rows = json.loads(run.stdout)
        self.assertEqual(len(rows), 6)
        for body, taken, laid in rows:
            self.assertLess(body, taken)
            self.assertLess(taken, 429)
            self.assertGreater(laid, 453)


if __name__ == '__main__':
    unittest.main()
