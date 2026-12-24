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


if __name__ == '__main__':
    unittest.main()
