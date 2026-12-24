"""Three moments of the ranch as they are drawn: the lambs and the bottle (web/maps/ranch_flock.js), the
partner that flies off with the letter (web/maps/ranch_bird.js), and Xiaomang, who makes room at the lamb
(web/ranch_people.js)."""
import json
import unittest
from math import cos, sin

from stories import ranch_stage
from stories.ranch_eggs import BIRDS
from test_map_ranch import HERE, WEB, node

STUBS = '''
const none = () => {}, c = new Proxy({}, { get: (o, k) => k in o ? o[k] : none, set: (o, k, v) => (o[k] = v, true) })
const at = p => p.map(v => Math.round(v))
'''


def page(name):
    return json.dumps((WEB/name).as_uri())


class Bottle(unittest.TestCase):
    def play(self, by, seconds=9, start=20):
        """The three lambs in every picture: [where, size, face, animation]; `by`: from when on each
        side feeds."""
        return node(STUBS + f'''
          import {{ lambs, TEAT }} from {page('maps/ranch_flock.js')}
          const by = {json.dumps(by)}, hold = {HERE['ranch_bottle']['hold']}, o = {{}}, out = []
          const art = new Proxy({{}}, {{ get: () => none }}), x = side => 45 * 24 + 12 + (side ? 15 : -15), y = 36 * 24 + 12
          for (let n = 0; n < {round(seconds*50)}; n++) {{
            const t = {start} + n / 50, objects = [], seen = [], on = by.map((from, side) => [side, n / 50 - from]).filter(q => q[1] >= 0)
            const row = on.length ? {{ ago: Math.min(...on.map(q => q[1])), n: 1, by: on.filter(q => q[1] < hold).map(([side, age]) => [side, age, 0, 0, 0, side]) }} : undefined
            const turns = []; c.rotate = a => turns.push(a)
            lambs.draw({{ t, o, objects, c, art, dark: 0, people: [[x(0), y], [x(1), y]], row: () => row, view: {{ x: 0, y: 0, w: 2000, h: 2000 }},
              wild: (form, u, v, face, anim, size) => seen.push([u, v, size, face, anim]) }})
            out.push(objects.map(([, f]) => {{ seen.length = turns.length = 0; f(); return [...seen[0], turns[0] || 0] }}))
          }}
          console.log(JSON.stringify([out, TEAT, [x(0), x(1)], y]))''')

    def test_they_run_and_never_jump(self):
        for by in ([1], [9, 1], [1, 1.3], [1, 5]):
            frames = self.play(by, 24)[0]
            for a, b in zip(frames, frames[1:]):
                for (u, v, *_), (x, y, *_) in zip(a, b):
                    # The hops go up and down; along the ground nobody is faster than a run.
                    self.assertLess(abs(u-x), 4.5, by)
                    self.assertLess(abs(v-y), 9, by)

    def test_the_mouth_is_on_the_teat(self):
        frames, teat, sides, ground = self.play([1, 1])
        for frame in frames[round(3.2*50):round(6.3*50)]:
            drinking = [lamb for lamb in frame if lamb[5]]
            self.assertEqual(2, len(drinking))
            for u, v, size, face, _, turn in drinking:
                side = 0 if u < 45*24+12 else 1
                d = 1 if side else -1
                self.assertEqual(2 if side else 6, face)  # towards the bottle
                self.assertGreater(-turn*-d, 0)  # the head goes up
                  # The mouth of the sprite: 10 px in front of the feet, 6.8 above; it turns about the
                # hind feet, 9.5 px behind.
                a, b, w = 19.5*size, 6.8*size, abs(turn)
                mouth = [u+d*9.5*size-d*(a*cos(w)-b*sin(w)), v-(b*cos(w)+a*sin(w))]
                self.assertLess(abs(mouth[0]-sides[side]-d*teat[0]), 3)
                self.assertLess(abs(mouth[1]-ground-teat[1]), 3)

    def test_alone_they_take_turns(self):
        frames, *_ = self.play([1])
        who = [next((i for i, lamb in enumerate(frame) if lamb[5]), None) for frame in frames]
        self.assertEqual(2, len({n for n in who if n is not None}))

    def test_the_milk_goes_down(self):
        got = node(f'''
          import {{ milk }} from {page('maps/ranch_flock.js')}
          console.log(JSON.stringify([0, 1, 2, 3, 4, 5, 6].map(milk)))''')
        self.assertEqual((1, 0), (got[0], got[-1]))
        self.assertEqual(sorted(got, reverse=True), got)


class Flight(unittest.TestCase):
    def test_higher_and_smaller_until_it_is_gone(self):
        way = node(f'''
          const B = await import({page('maps/ranch_bird.js')})
          console.log(JSON.stringify(Array.from({{ length: 64 }}, (_, n) => B.flying(n / 10, 500, 400))))''')
        up = way[30:]
        for a, b in zip(up, up[1:]):
            self.assertGreaterEqual(b['h'], a['h'])
            self.assertLessEqual(b['size'], a['size']+1e-9)
        self.assertGreater(up[-1]['h'], 250)
        self.assertLess(up[-1]['size'], .3)
        self.assertTrue(all(abs(a['x']-b['x']) < 20 and abs(a['h']-b['h']) < 20 for a, b in zip(way, way[1:])))

    def test_the_view_follows_and_comes_back_to_the_child(self):
        """Both halves of the couch in step: a picture apart, the picture would tear at the seam."""
        views = node(f'''
          const R = await import({page('ranch_people.js')}), out = []
          const kid = {{ at: [1020, 420], face: 6 }}, scene = {{ id: 1, cast: {{ kid }}, says: [] }}
          for (let n = 0; n < 900; n++) {{
            const t = 5 + n / 50, trip = {{ ranch: {{ t, hour: 10, acts: n > 200 ? {{ bird: {{ at: 9, spot: [1044, 420], form: 'pidgeot' }} }} : {{}} }}, spots: [], eggs: {{ scene: n > 50 && n < 760 ? scene : null, props: n > 50 && n < 760 ? [['letter_bird.letter', 42, 17, 'hand']] : [] }} }}
            out.push([0, 1].map(me => R.camera(trip, me, 950, 440, [950 + me * 24, 440], t, true).slice(0, 2)))
          }}
          console.log(JSON.stringify(out))''')
        self.assertTrue(all(a == b for a, b in views))
        self.assertEqual([950, 440], views[40][0])
        self.assertLess(views[200+round(5.5*50)][0][1], 260)  # up with the bird
        x, y = views[200+round(8.8*50)][0]  # at the child again, while it looks up
        self.assertLess(abs(x-1020)+abs(y-400), 40)
        self.assertEqual([950, 440], views[-1][0])
        for (a, _), (b, _) in zip(views, views[1:]):
            self.assertLess(abs(a[0]-b[0])+abs(a[1]-b[1]), 16)

    def test_other_maps_have_no_ranch(self):
        got = node(f'''
          const R = await import({page('ranch_people.js')})
          console.log(JSON.stringify([undefined, null, {{}}, {{ spots: [], eggs: {{ scene: null }} }}, {{ eggs: {{ scene: {{ cast: {{ kid: {{ at: [1, 2] }} }} }} }} }}]
            .map(trip => R.camera(trip, 0, 300, 200, [300, 200], 5, false))))''')
        self.assertEqual([[300, 200]]*5, got)

    def test_the_server_keeps_the_flight_until_it_is_over(self):
        code = (WEB/'maps/ranch_bird.js').read_text(encoding='utf-8')
        self.assertIn(f"OVER = {ranch_stage.SHOWS['bird']}\n", code)

    def test_every_messenger_has_a_mouth(self):
        """The tip of the face in the picture; from the side it is in front of the body."""
        from PIL import Image
        from transport import resources
        keys = {form: key for key, form in resources.species_by_id.items()}
        table = {}
        for form in [*BIRDS, 'mareep']:
            if form in resources.missing_art:
                continue
            name = f'{keys[form]}Idle'
            w, h, _ = resources.sprites[name]
            sheet = Image.open(resources.sprite_files[f'/{name}.png']).convert('RGBA')
            row = min(6, sheet.height//h-1)
            alpha = sheet.crop((0, row*h, w, row*h+h)).getchannel('A')
            table[form] = [w, h, list(alpha.tobytes()), alpha.point(lambda a: 255*(a > 128)).getbbox()]
        if not table:
            self.skipTest('the creatures are stand-ins')
        got = node(f'''
          const M = await import({page('world/mouth.js')}), T = {json.dumps(table)}
          console.log(JSON.stringify(Object.fromEntries(Object.entries(T).map(([form, [w, h, a]]) => {{
            const px = new Uint8Array(w * h * 4); a.forEach((v, n) => px[n * 4 + 3] = v)
            return [form, M.tip(px, w, h, M.OWN[form])] }}))))''')
        for form, (x, y) in got.items():
            left, top, right, bottom = table[form][3]
            with self.subTest(form):
                self.assertLess(x, 0)
                self.assertGreaterEqual(x, -(right-left)/2-.5)
                self.assertLess(y, -(bottom-top)*.2)
                self.assertGreater(y, -(bottom-top))


class Xiaomang(unittest.TestCase):
    def test_she_never_stands_where_somebody_lays_the_blanket(self):
        """Her place beside the lamb is free as soon as somebody is there; she watches from behind the
        parasol the whole time, and comes back when they have left."""
        got = node(STUBS + f'''
          const R = await import({page('ranch_people.js')}), seen = [], out = []
          const art = new Proxy({{ hero: (look, x, y, face) => seen.push([look, x, y, face]) }}, {{ get: (o, k) => k in o ? o[k] : none }})
          const s = {{ id: 'ranch_fraud', trainer: 8, mood: 'crying', state: '' }}
          for (let n = 0; n < 17 * 50 * 3; n++) {{
            const t = 100 + n / 50, there = n > 17 * 50 + 500 && n < 17 * 50 + 1100, objects = []
            seen.length = 0
            R.pair(art, c, objects, s, 800, 700, [700, 760], t, 17 * 9 + n / 50, 0, 0, there, there && n > 17 * 50 + 550 && n < 17 * 50 + 850)
            objects.forEach(([, f]) => f())
            const mate = seen.find(q => q[0] !== 8)
            out.push([there, mate[1] - 800, mate[2] - 772, mate[3]])
          }}
          console.log(JSON.stringify(out))''')
        # On her knees she is drawn 5 px lower; her feet stay where they are.
        got = [[there, x, 2 if y == 7 else y, face] for there, x, y, face in got]
        start = 17*50+500
        self.assertTrue(any(y > -5 for there, _, y, _ in got[:start]))  # she crouches beside it before
        for n, (there, x, y, face) in enumerate(got):
            if there and n > start+45:
                self.assertLess(y, -30, n)
            if start+150 < n < 17*50+850:
                self.assertEqual((-35, 0), (round(y), face), n)
        self.assertTrue(any(y > -5 for there, _, y, _ in got[17*50+1100:]))
        for n, ((_, a, b, _), (_, x, y, _)) in enumerate(zip(got, got[1:])):
            self.assertLess(abs(a-x)+abs(b-y), 3.5, (n, got[n:n+2]))


if __name__ == '__main__':
    unittest.main()
