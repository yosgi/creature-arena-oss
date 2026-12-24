"""The fishing rod (web/rod.js): held in both hands towards the float, with the line at its tip."""
import json
import subprocess
import unittest
from pathlib import Path

WEB = (Path(__file__).parents[1]/'web').as_uri()+'/'
SETUP = """
globalThis.localStorage={getItem:()=>null,setItem(){}}
const R=await import('%srod.js')
const SIDES={0:[0,1],2:[-1,0],4:[0,-1],6:[1,0]}, X=132, Y=132
// The line of a trainer in cell (5,5) looking that way, e seconds after the cast; a bite comes after 9.
let id=0
const line=(face,e,phase='wait')=>({id:++id,x:5+SIDES[face][0],y:5+SIDES[face][1],t:e,nib:[4],bite:9,phase})
const out=v=>console.log(JSON.stringify(v))
""" % WEB


def node(body):
    run = subprocess.run(['node', '--input-type=module', '-e', SETUP+body], capture_output=True, text=True, timeout=60)
    if run.stderr:
        raise AssertionError(run.stderr)
    return json.loads(run.stdout)


class RodTests(unittest.TestCase):
    def test_the_trainer_looks_at_the_float_and_holds_the_rod(self):
        for face, rod, points in node("""
          out([0,2,4,6].flatMap(face=>[0,.2,.4,.7,2,4.1,9.5].map(e=>{ const q=R.rodOf(line(face,e),X,Y,50); return [face,q,R.rodPoints(q)] })))"""):
            with self.subTest(face=face, tip=rod['tip']):
                self.assertEqual(face, rod['face'])
                self.assertIn(rod['grip'], rod['hands'])
                for x, y in rod['hands']:
                    self.assertLessEqual(abs(x), 13)
                    self.assertTrue(-24 <= y <= -2)
                self.assertTrue(any(abs(x-rod['grip'][0]) < 1 and abs(y-rod['grip'][1]) < 1 for x, y in points))
                self.assertAlmostEqual(rod['tip'][0], points[-1][0])
                self.assertAlmostEqual(rod['tip'][1], points[-1][1])
                if face in (2, 6):
                    self.assertEqual(face == 6, rod['grip'][0] > 0)

    def test_a_rider_holds_it_beside_the_head_of_the_mount(self):
        ahead, side, foot = node("out([R.rodOf(line(0,3),X,Y,50,true),R.rodOf(line(6,3),X,Y,50,true),R.rodOf(line(6,3),X,Y,50)])")
        self.assertGreaterEqual(ahead['grip'][0], 16)
        self.assertEqual(foot, side)

    def test_the_float_flies_out_and_a_bite_pulls_the_rod_down(self):
        for start, flying, wait, bite, lift, fight in node("""
          out([0,2,4,6].map(face=>{ const at=(e)=>R.rodOf(line(face,e),X,Y,50), fish=line(face,9.5,'fight')
            const first=R.rodOf(fish,X,Y,60), up=R.rodOf(fish,X,Y,60.2), then=R.rodOf(fish,X,Y,62)
            return [at(0).fly,at(.65).fly,at(3),at(9.5),up,then] }))"""):
            self.assertEqual(0, start)
            self.assertTrue(0 < flying < 1)
            self.assertEqual(1, wait['fly'])
            self.assertGreater(bite['tip'][1], wait['tip'][1]+5)
            self.assertLess(lift['tip'][1], bite['tip'][1])
            self.assertGreater(fight['bend'], wait['bend'])

    def test_the_float_lies_in_the_water_it_was_thrown_into(self):
        for face, (x, y), cast in node("""
          out([0,2,4,6].map(face=>{ const l=line(face,3); return [face,R.floatAt(l,X,Y),l] }))"""):
            with self.subTest(face=face):
                self.assertTrue(cast['x']*24 <= x <= cast['x']*24+24)
                self.assertTrue(cast['y']*24-4 <= y <= cast['y']*24+24)


if __name__ == '__main__':
    unittest.main()
