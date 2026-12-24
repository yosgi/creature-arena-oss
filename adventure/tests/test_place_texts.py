"""A message of one place does not follow a player through a door (web/field/place_texts.js)."""
import json
import re
import shutil
import subprocess
import unittest
from pathlib import Path

WEB = Path(__file__).resolve().parents[1]/'web'
CODE = '''
const {placeTexts} = await import(%r)
const q = placeTexts(), out = []
out.push(q.enter(9), q.fresh([5, 'ladder']), q.fresh([5, 'ladder']))   // shown once
out.push(q.enter(9), q.enter(20))                                       // the next room: away with it
out.push(q.fresh([5, 'ladder']), q.fresh([6, 'here']), q.fresh(null))   // never again, but new ones are
q.forget()
out.push(q.enter(20), q.fresh([6, 'here']))                             // another game
console.log(JSON.stringify(out))
''' % (WEB/'field/place_texts.js').as_uri()


class PlaceTexts(unittest.TestCase):
    @unittest.skipUnless(shutil.which('node'), 'needs node')
    def test_message_stays_in_its_place(self):
        done = subprocess.run(['node', '--input-type=module', '-e', CODE], capture_output=True, text=True,
                              timeout=60)
        self.assertEqual(done.returncode, 0, done.stderr[-800:])
        self.assertEqual([False, True, False, False, True, False, True, False, False, True],
                         json.loads(done.stdout))

    def test_every_change_of_place_hides_the_box(self):
        field = (WEB/'field.js').read_text(encoding='utf-8')
        change = re.search(r'function changeRegion\(z\) \{(.*?)\n\}', field, re.S).group(1)
        self.assertIn('if(texts.enter(z)) hideToast()', change)
        # The page really hands the function over.
        self.assertRegex((WEB/'game.js').read_text(encoding='utf-8'), r'field\.mount\([^\n]*, hideToast\)')


if __name__ == '__main__':
    unittest.main()
