"""The map of the Misty Woods: its places and small things can be walked to, old saves are moved out
of what is a tree now, and the fog opens where somebody stands, a lamp burns or a bell was rung.
"""
import json
import subprocess
import unittest
from collections import deque
from pathlib import Path

from activities import map_play as P
from rooms.saves import REMODELED_REGIONS, town_walkable
from world import map_detail as D
from world.places import SPOTS
from world.regions import GATES, MAPS, PASSABLE, Z, cell, center, clear, neighbours

WEB = Path(__file__).parents[1] / 'web'
WOODS = Z('fog_woods')
HERE = {k: s for k, s in P.SPOTS.items() if s['z'] == WOODS}
FAKE = '''
  let made=0
  const context=log=>new Proxy({},{get:(o,k)=>k in o?o[k]:k==='createRadialGradient'?()=>({addColorStop(){}}):k==='createImageData'?(w,h)=>({data:new Uint8ClampedArray(w*h*4)}):(...a)=>{log?.push([String(k),o.globalCompositeOperation,...a.filter(v=>typeof v==='number')])},set:(o,k,v)=>(o[k]=v,true)})
  const logs=[]
  globalThis.document={createElement:()=>{made++;const log=[];logs.push(log);const c=context(log);return {width:0,height:0,getContext:()=>c,log}}}
'''


def node(js):
    out = subprocess.run(['node', '--input-type=module', '-e', js], capture_output=True, text=True, timeout=60)
    if out.returncode:
        raise AssertionError(out.stderr[-1500:])
    return json.loads(out.stdout)


class Layout(unittest.TestCase):
    def reach(self, start):
        seen, todo = {start}, deque([start])
        while todo:
            for q in neighbours(*todo.popleft()):
                if q not in seen and MAPS[WOODS]['rows'][q[1]][q[0]] in PASSABLE:
                    seen.add(q)
                    todo.append(q)
        return seen

    def test_every_district_story_place_and_small_thing_can_be_walked_to(self):
        seen = self.reach((10, 24))
        places = {'halt': (18, 6), 'nets': (24, 10), 'hollow': (30, 18), 'clearing': (53, 13), 'gate': (59, 24),
                  'still pool': (14, 36), 'lower shore': (48, 35), 'ditch': (47, 42), 'deep wood': (30, 40),
                  **{k: (s['x'], s['y']) for k, s in SPOTS.items() if s['z'] == WOODS},
                  **{g['name']: (g['x'], g['y']) for g in GATES[WOODS]}, **{k: s['at'] for k, s in HERE.items()}}
        for name, at in places.items():
            self.assertIn(at, seen, name)

    def test_a_bell_in_the_picture_is_a_bell_one_can_ring(self):
        js = f'''import {{BELLS}} from {json.dumps((WEB / 'maps/fog_woods_live.js').as_uri())}
          console.log(JSON.stringify(BELLS))'''
        posts = {(x, y) for kind, x, y, *_ in D.PROPS['fog_woods'] if kind == 'fw_bellpost'}
        bells = node(js)
        self.assertEqual(posts, {(x, y) for _, x, y in bells})
        for key, x, y in bells:
            self.assertEqual((x, y+1), HERE[key]['at'])

    def test_an_old_save_in_what_is_a_tree_now_is_moved_out(self):
        self.assertIn(WOODS, REMODELED_REGIONS)
        for old in ((4, 14), (22, 38), (50, 28), (56, 34), (32, 13)):
            pos = town_walkable(center(*old), WOODS)
            self.assertTrue(clear(pos, WOODS), (old, cell(pos)))


class Fog(unittest.TestCase):
    def draw(self, body):
        return node(f'''{FAKE}
          import {{fog, hue, noiseAt}} from {json.dumps((WEB / 'maps/fog_woods_fog.js').as_uri())}
          const view={{x:400,y:300,w:430,h:240}}, c=context()
          {body}''')

    def test_no_canvas_is_made_after_the_first_picture(self):
        """New canvases in every frame are what makes a game stutter."""
        out = self.draw('''fog(c,view,{t:1,thick:2,opens:[[600,400,0,1]]});const first=made
          for(let n=0;n<300;n++)fog(c,{...view,x:400+n*3},{t:1+n/60,thick:n%3,minutes:n*5,opens:[[600+n,400,0,1]]})
          console.log(JSON.stringify([first,made]))''')
        self.assertEqual(out[0], out[1])

    def test_it_opens_only_for_what_is_in_view(self):
        out = self.draw('''fog(c,view,{t:1,thick:2,opens:[[600,400,0,1],[620,420,60,.5],[9000,9000,80,1],[600,400,80,0]]})
          console.log(JSON.stringify(logs.flat().filter(q=>q[0]==='drawImage'&&q[1]==='destination-out').length))''')
        self.assertEqual(2, out)

    def test_the_banks_meet_at_their_edges(self):
        out = self.draw('console.log(JSON.stringify([0,31,77].map(y=>Math.abs(noiseAt(0,y)-noiseAt(128,y)))))')
        self.assertLess(max(out), 1e-9)

    def test_it_is_darker_at_night(self):
        day, night = self.draw('console.log(JSON.stringify([hue(720),hue(0)]))')
        self.assertLess(sum(night), sum(day) * .7)


if __name__ == '__main__':
    unittest.main()
