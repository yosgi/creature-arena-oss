"""The numbers of the arena's graphics objects are used again (server/transport/web_names.py). They were not, and the page
grew with every battle. The changed code itself runs here, in Node."""
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

from transport.web_names import AGAIN, GROWS, reuse_names

# As a battle does it: 300 things stay, 260 more are made for every picture and freed after it.
BATTLE = '''
const GL = { counter: 1, buffers: [], vaos: [], syncs: [], programs: [], shaders: [], contexts: [], %s }
const make = (table, what) => { const id = GL.getNewId(table); if (!id || table[id]) throw Error('number ' + id + ' is taken'); table[id] = what; return id }
const stay = Array.from({ length: 300 }, (_, n) => [make(GL.buffers, 'stays ' + n), n])
const both = [make(GL.programs, 'p'), make(GL.shaders, 's'), make(GL.programs, 'p'), make(GL.shaders, 's')]
let before = [], longest = 0
for (let picture = 0; picture < 5000; picture++) {
  const now = []
  for (let k = 0; k < 130; k++) for (const table of [GL.buffers, GL.vaos]) now.push([table, make(table, 'short')])
  now.push([GL.syncs, make(GL.syncs, 'fence')])
  for (const [table, id] of before) table[id] = null
  before = now
  longest = Math.max(longest, GL.buffers.length, GL.vaos.length, GL.syncs.length)
}
console.log(JSON.stringify({ longest, kept: stay.every(([id, n]) => GL.buffers[id] === 'stays ' + n), apart: new Set(both).size }))
'''


def battle(code):
    done = subprocess.run(['node', '-e', BATTLE % code], capture_output=True, text=True, timeout=60)
    if done.returncode:
        raise AssertionError(done.stderr[-600:])
    return json.loads(done.stdout)


class Names(unittest.TestCase):
    def test_a_long_battle_does_not_grow_the_tables(self):
        self.assertGreater(battle(GROWS)['longest'], 1_000_000)  # what the export does by itself
        got = battle(AGAIN)
        self.assertLess(got['longest'], 5000)
        self.assertTrue(got['kept'])
        self.assertEqual(4, got['apart'])  # programs and shaders never share a number

    def test_the_export_is_changed_once_and_an_unknown_one_is_refused(self):
        with tempfile.TemporaryDirectory() as folder:
            script = Path(folder)/'index.js'
            script.write_text('var GL={counter:1,'+GROWS+'};')
            reuse_names(script)
            reuse_names(script)
            self.assertEqual('var GL={counter:1,'+AGAIN+'};', script.read_text())
            script.write_text('another export')
            with self.assertRaises(RuntimeError):
                reuse_names(script)

    def test_the_build_does_it_and_its_mark_knows(self):
        from transport.arena_build import SOURCES
        self.assertIn('adventure/server/transport/web_names.py', SOURCES)
        self.assertIn('python3 adventure/server/transport/web_names.py',
                      (Path(__file__).resolve().parents[1]/'build_battle.sh').read_text())


if __name__ == '__main__':
    unittest.main()
