"""The woods of the lake and of the Misty Woods stand as they were approved. Both choose their trees with
web/maps/grove.js: a change made there for one map must not plant the other anew without anybody noticing."""
import hashlib
import json
import subprocess
import unittest
from pathlib import Path

from world.regions import MAPS, Z

WEB = Path(__file__).resolve().parents[1]/'web'
# Trees of the map, and a fingerprint of the picture chosen for each. If the map or its trees change on purpose,
# look at the whole map and write the new values here.
APPROVED = {'starfall_lake': (759, '81a70a9a0653'), 'fog_woods': (1495, 'b7dcdc69d130')}


class Grove(unittest.TestCase):
    def test_every_tree_is_the_approved_one(self):
        for zone, approved in APPROVED.items():
            with self.subTest(zone):
                url = (WEB/'maps'/f'{zone}_trees.js').as_uri()
                rows = json.dumps([str(row) for row in MAPS[Z(zone)]['rows']])
                script = (f"globalThis.document = {{ createElement: () => ({{ getContext: () => ({{}}) }}) }}\n"
                          f"const {{ default: T }} = await import('{url}'), rows = {rows}\n"
                          "console.log(rows.flatMap((r, y) => [...r].flatMap((c, x) => c === 'T' ? [T.pick(rows, x, y)] : [])).join())")
                out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=60)
                self.assertEqual('', out.stderr)
                picks = out.stdout.strip()
                self.assertEqual(approved, (len(picks.split(',')), hashlib.sha1(picks.encode()).hexdigest()[:12]))


if __name__ == '__main__':
    unittest.main()
