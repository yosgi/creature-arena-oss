"""Lamps on people (web/lit_by.js): who is lit, from which side and how much."""
import json
import shutil
import subprocess
import unittest
from pathlib import Path

URL = (Path(__file__).resolve().parents[1]/'web/lit_by.js').as_uri()
CODE = '''
const {litBy} = await import(%r)
const lamps = [{x: 100, y: 100, r: 60}, {x: 220, y: 100, r: 60, color: [1, 2, 3], power: .5}]
const q = (x, y, dark = 1) => litBy(lamps, x, y, dark)
console.log(JSON.stringify({day: q(100, 100, 0), far: q(160, 180), under: q(100, 100), left: q(80, 100),
  edge: q(157, 100), dusk: q(100, 100, .5), second: q(210, 100), none: litBy([], 0, 0, 1)}))
''' % URL


@unittest.skipUnless(shutil.which('node'), 'needs node')
class LitBy(unittest.TestCase):
    def test_nearest_lamp(self):
        done = subprocess.run(['node', '--input-type=module', '-e', CODE], capture_output=True, text=True,
                              timeout=60)
        self.assertEqual(done.returncode, 0, done.stderr[-800:])
        got = json.loads(done.stdout)
        for key in ('day', 'far', 'none', 'edge'):
            self.assertIsNone(got[key], key)
        self.assertEqual((1, 0), (got['under']['k'], got['under']['dx']))
        self.assertGreater(got['left']['dx'], 0)
        self.assertLess(got['left']['k'], 1)
        self.assertEqual(.5, got['dusk']['k'])
        self.assertEqual([1, 2, 3], got['second']['color'])
        self.assertLessEqual(got['second']['k'], .5)


    def test_lamps_outdoors_are_those_painted_on_the_ground(self):
        code = '''
const {lampsOutside} = await import(%r), {litBy} = await import(%r), {NIGHT} = await import(%r)
const view = {x: 0, y: 0, w: 400, h: 300}
const fixed = [{x: 100, y: 100, r: 50, color: '#ff8000'}, {x: 900, y: 100, r: 50}]
const moving = [{x: 300, y: 100, r: 40}, {x: 200, y: 100, r: 50, hand: true}, {x: 250, y: 200, r: 50, strength: 0}]
const at = (minutes, more = {}) => { const q = lampsOutside({minutes, fixed, ...more}, moving, view); return q && {dark: q.dark, lamps: q.lamps.map(l => [l.x, l.power, ...l.color])} }
const night = lampsOutside({minutes: 1320, fixed}, moving, view), one = litBy(night.lamps, 80, 118, night.dark)
console.log(JSON.stringify({noon: at(720), evening: at(1010), night: at(1320), room: at(1320, {own: true}), cave: at(1320, {look: {roof: true}}), side: one.dx}))
''' % tuple((URL.rsplit('/', 1)[0]+'/'+name) for name in ('world/lamplight.js', 'lit_by.js', 'daylight.js'))
        done = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True, timeout=60)
        self.assertEqual(done.returncode, 0, done.stderr[-800:])
        got = json.loads(done.stdout)
        self.assertEqual([None]*3, [got[k] for k in ('noon', 'room', 'cave')])
        # Neither the lantern in a hand, nor what is far away or out.
        self.assertEqual([[100, 1, 255, 128, 0], [300, 1, 255, 185, 71]], got['night']['lamps'])
        self.assertGreater(got['night']['dark'], .5)
        self.assertGreater(got['side'], 0)
        # A street lamp is still off in the early evening, a fire already burns.
        self.assertTrue(got['evening'] is None or [q[0] for q in got['evening']['lamps']] == [300])


if __name__ == '__main__':
    unittest.main()
