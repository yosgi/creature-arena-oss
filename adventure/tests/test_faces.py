"""Faces in web/trainer_art.js: rounded chins, and different shapes for different people."""
import json
import subprocess
import unittest
from pathlib import Path

WEB = Path(__file__).resolve().parents[1] / 'web'
SCRIPT = '''
import { CELL, SHEET, PEOPLE, FACES, lookOf, trainerPixels } from '%s/trainer_art.js'
const RIGHT = 0, DOWN = 18
const draw = spec => {
  const bytes = trainerPixels(spec), skin = [1, 3, 5].map(i => parseInt(spec.skin.slice(i, i + 2), 16))
  // First and last pixel of skin, lit or shaded, in rows 16-21; the hands are lower.
  const rows = col => Array.from({ length: 6 }, (_, k) => {
    const y = 16 + k, xs = []
    for (let x = 0; x < CELL; x++) { const o = (y * SHEET + col * CELL + x) * 4; if (skin.every((v, i) => bytes[o + i] === v) || skin.every((v, i) => bytes[o + i] === Math.round(v * .84))) xs.push(x) }
    return xs.length ? [xs[0], xs.at(-1)] : null
  })
  return { style: spec.style, hat: spec.hat, face: spec.face, front: rows(DOWN), side: rows(RIGHT) }
}
// With short hair, since locks may hang over the face.
const people = PEOPLE.map((who, n) => ({ ...draw({ ...lookOf(n), style: 'neat' }), style: who.style }))
// The same person with each shape.
const shapes = Object.keys(FACES).map(face => draw({ ...lookOf(0), face }))
console.log(JSON.stringify({ people, shapes, faces: FACES }))
'''


class Faces(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        done = subprocess.run(['node', '--input-type=module', '-e', SCRIPT % WEB.as_uri()], capture_output=True, text=True, check=True)
        cls.people, cls.shapes, cls.faces = json.loads(done.stdout).values()

    def test_faces_narrow_towards_the_chin(self):
        for n, person in enumerate(self.people):
            with self.subTest(person=n):
                # Rows 19-21: mouth, jaw, tip of the chin. Hair may cover the cheeks above.
                mouth, jaw, chin = [b - a + 1 for a, b in person['front'][3:]]
                self.assertGreaterEqual(mouth, chin + 2)
                self.assertGreater(jaw, chin)
                self.assertLessEqual(chin, 6)

    def test_the_profile_has_a_nose_and_a_chin(self):
        """From the side: the nose stands out from the brow and the lips, the chin comes forward
        below it instead of running back to the neck, and rounds off underneath.
        """
        for name, shape in self.faces.items():
            brow, eyes, nose, lips, chin, under = [front for _, front in shape['side']]
            with self.subTest(face=name):
                self.assertGreater(nose, brow)
                self.assertGreater(nose, lips)
                self.assertLessEqual(lips - chin, 1)
                self.assertGreaterEqual(nose - under, 1)


    def test_the_shapes_differ_on_the_screen(self):
        self.assertEqual(len(self.shapes), 5)
        for view in ('front', 'side'):
            self.assertEqual(len({str(p[view]) for p in self.shapes}), 5, view)

    def test_players_with_the_same_hair_have_different_faces(self):
        players = self.people[:8]
        self.assertEqual({p['face'] for p in players}, {p['face'] for p in self.shapes})
        for n, one in enumerate(players):
            for other in players[:n]:
                if one['style'] == other['style']:
                    self.assertNotEqual(one['front'], other['front'])
                    self.assertNotEqual(one['side'], other['side'])
        # Residents may share a face, but then wear something else on the head.
        looks = [(p['style'], p['hat'], p['face']) for p in self.people]
        self.assertEqual(len(looks), len(set(looks)))


if __name__ == '__main__':
    unittest.main()
