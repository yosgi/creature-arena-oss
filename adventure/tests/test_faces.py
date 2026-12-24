"""Faces in web/trainer_art.js: rounded chins, and different shapes for different people."""
import json
import subprocess
import unittest
from pathlib import Path

WEB = Path(__file__).resolve().parents[1] / 'web'
SCRIPT = '''
import { PEOPLE, lookOf, trainerPixels } from '%s/trainer_art.js'
const RIGHT = 0, DOWN = 18, out = []
for (let n = 0; n < PEOPLE.length; n++) {
  const spec = lookOf(n), bytes = trainerPixels(spec), skin = [1, 3, 5].map(i => parseInt(spec.skin.slice(i, i + 2), 16))
  // First and last pixel of skin, lit or shaded, in rows 16-21; the hands are lower.
  const rows = col => Array.from({ length: 6 }, (_, k) => {
    const y = 16 + k, xs = []
    for (let x = 0; x < 24; x++) { const o = (y * 576 + col * 24 + x) * 4; if (skin.every((v, i) => bytes[o + i] === v) || skin.every((v, i) => bytes[o + i] === Math.round(v * .84))) xs.push(x) }
    return xs.length ? [xs[0], xs.at(-1)] : null
  })
  out.push({ face: spec.face, front: rows(DOWN), side: rows(RIGHT) })
}
console.log(JSON.stringify(out))
'''


class Faces(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        done = subprocess.run(['node', '--input-type=module', '-e', SCRIPT % WEB.as_uri()], capture_output=True, text=True, check=True)
        cls.people = json.loads(done.stdout)

    def test_faces_narrow_towards_the_chin(self):
        for n, person in enumerate(self.people):
            with self.subTest(person=n):
                # Rows 19-21: mouth, jaw, tip of the chin. Hair may cover the cheeks above.
                mouth, jaw, chin = [b - a + 1 for a, b in person['front'][3:]]
                self.assertGreaterEqual(mouth, chin + 2)
                self.assertGreater(jaw, chin)
                self.assertLessEqual(chin, 6)
                # From the side the profile runs back from the nose to the chin.
                self.assertGreaterEqual(person['side'][2][1] - person['side'][5][1], 2)

    def test_people_do_not_share_one_face(self):
        shapes = [p['face'] for p in self.people]
        self.assertEqual(set(shapes), {'round', 'oval', 'heart', 'slim', 'firm'})
        # The eight players come first, and nobody looks like the one next to them.
        self.assertGreaterEqual(len(set(shapes[:8])), 5)
        self.assertTrue(all(a != b for a, b in zip(shapes, shapes[1:])))


if __name__ == '__main__':
    unittest.main()
